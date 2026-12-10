# The reference of the command tk_chooseColor. The format is the format
# of ztcl (docs/dev/reference-format.md in the ztcl repository).

command tk_chooseColor {
    area dialogs
    kind command
    since 1.0.0-beta.1
    synopsis {tk_chooseColor ?-option VALUE ...?}
    summary {Shows a dialog to choose a color, and gives the color in the form `#RRGGBB`.}
    description {
        Shows a modal dialog of colors, waits until the user chooses a color or cancels, and gives the color as `#` and six hex digits in lower case. A cancel gives an empty string.

        On Windows and macOS, the dialog is the color dialog of the platform. The other backends show a dialog that ztk draws with its widgets: 24 swatches of color, a preview, a scale for each of red, green, and blue, and a field for the hex value. The Return key gives the color of the dialog, and the Escape key cancels. In the web build, the dialog is a frame over the window of its parent.

        While the dialog waits, the events of the app run, such as `after` timers. A test can answer the dialog with a timer that sends a key, as the examples do.
    }
    returns {The color as `#rrggbb`, or an empty string after a cancel.}
    difference {On Linux and the other backends with no color dialog of the platform, ztk draws the dialog with its own widgets and theme. Tk 8.6.16 on X11 draws a dialog of its own.}
    difference {The errors of the options have the `-errorcode` `NONE`. Tk 8.6.16 gives codes such as `TK LOOKUP OPTION`. A bad color has the code of Tk.}
    see {tk_messageBox}
    example {
        after 10 {event generate [focus] <Key-Return>}
        tk_chooseColor -initialcolor orange
    } {#ffa500} -note {The timer presses Return, so the dialog gives its first color.}
    example {
        after 10 {event generate [focus] <Key-Escape>}
        tk_chooseColor -initialcolor blue
    } {} -note {Escape cancels the dialog.}
    error {tk_chooseColor -color red} {bad option "-color": must be -initialcolor, -parent, or -title} NONE
    error {tk_chooseColor -title} {value for "-title" missing} NONE
    option -initialcolor {
        value COLOR
        type color
        default {}
        summary {The color that the dialog shows at the start.}
        description {
            Any color of Tk, such as `red` or `#1e90ff`. With no initial color, the dialog starts with the last color that it gave, as in Tk, or the gray `#808080` at first.
        }
        example {
            after 10 {event generate [focus] <Key-Return>}
            tk_chooseColor -initialcolor #1E90FF
        } {#1e90ff}
        example {
            after 10 {event generate [focus] <Key-Return>}
            tk_chooseColor
        } {#1e90ff} -note {The last color that the dialog gave, from the example before.}
        error {tk_chooseColor -initialcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
        error {tk_chooseColor -initialcolor #12345z} {invalid color name "#12345z"} {TK VALUE COLOR}
    }
    option -parent {
        value WINDOW
        type window
        default .
        summary {The window that the dialog belongs to.}
        description {
            The dialog shows over the toplevel of WINDOW. The window must exist.
        }
        example {
            toplevel .paint
            after 10 {event generate [focus] <Key-Return>}
            tk_chooseColor -parent .paint -initialcolor red
        } {#ff0000}
        error {tk_chooseColor -parent .nope} {bad window path name ".nope"} NONE
    }
    option -title {
        value TEXT
        type string
        summary {The title of the window of the dialog.}
        description {
            The default is `Choose a color`, in the language of msgcat for the dialog that ztk draws.
        }
        example {
            after 10 {
                set ::title [wm title .__tk__color]
                event generate [focus] <Key-Return>
            }
            tk_chooseColor -title "Text color"
            set ::title
        } {Text color}
        error {tk_chooseColor -title} {value for "-title" missing} NONE
    }
}
