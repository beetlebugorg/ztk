# The reference of the command ztk::announce. The format is the format of
# ztcl (docs/dev/reference-format.md in the ztcl repository).

command ztk::announce {
    area widgets
    kind command
    since 1.0.0-beta.26
    synopsis {ztk::announce ?TEXT? ?-politeness polite|assertive?}
    summary {Gives a text to the screen reader, with no widget and with the focus where it is.}
    description {
        TEXT is the text that the screen reader says. A polite text, the default, waits until the screen reader ends what it says; an assertive text stops it. An empty text says nothing.

        With no argument, the command gives the last 32 texts said, of `ztk::announce` and of the live regions of [`ztk::accessible`](commands/accessible/), the oldest first, as a list of the politeness and the text of each one.

        The text goes to AT-SPI on Linux on Wayland, to UI Automation on Windows, to VoiceOver on macOS and iOS, and to a region of the page with `aria-live` on the web. X11, Android, and headless have no screen reader: the text goes only to the list. The output of a script does not change.
    }
    returns {An empty string, or the list of the texts said with no argument.}
    example {
        label .status -text ""
        pack .status
        ztk::accessible .status -role status
        ztk::announce "Milk is already on the list."
        .status configure -text "2 items"
        update
        ztk::announce
    } {polite {Milk is already on the list.} polite {2 items}}
    error {ztk::announce a b} {wrong # args: should be "ztk::announce ?text? ?-politeness polite|assertive?"} {TCL WRONGARGS}
    error {ztk::announce hi -loud 1} {bad option "-loud": must be -politeness} {TCL LOOKUP INDEX option -loud}
    error {ztk::announce hi -politeness off} {bad politeness "off": must be polite or assertive} {TCL LOOKUP INDEX politeness off}
}
