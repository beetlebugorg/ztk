# The reference of the command tk_messageBox. The format is the format
# of ztcl (docs/dev/reference-format.md in the ztcl repository).

command tk_messageBox {
    area dialogs
    kind command
    since 1.0.0-beta.1
    synopsis {tk_messageBox ?-option VALUE ...?}
    summary {Shows a message with a set of buttons, waits for the user to click one, and gives its name.}
    description {
        Shows a modal dialog with an icon, the text of `-message` and `-detail`, and the buttons of `-type`. The command waits until the user clicks a button, and gives the name of that button, such as `ok` or `yes`. The Return key clicks the focused button. At the start, the focus is on the button of `-default`. The Escape key and the close button of the window give the answer `cancel`, or `no`, `abort`, or `ok` for a type with no `cancel` button.

        On Windows, macOS, and iOS, the dialog is the message box of the platform. The other backends show a dialog that ztk draws with its widgets: a toplevel of the class `Dialog` with a grab. In the web build, the dialog is a frame of the class `Dialog` over the window of its parent. The texts of the buttons come from the messages of msgcat in the namespace `::tk`, so an app can translate them.

        While the dialog waits, the events of the app run, such as `after` timers. A test can answer the dialog with a timer that sends a key, as the examples do. On the headless backend, `ztk::inject . dialog NAME` gives the next dialog the answer NAME at once, and `ztk::inject . dialog` with no name gives the answer of its cancel.
    }
    returns {The name of the button: `abort`, `retry`, `ignore`, `ok`, `cancel`, `yes`, or `no`.}
    difference {On Linux and the other backends with no message box of the platform, ztk draws the dialog with its own widgets and theme. Tk 8.6.16 on X11 draws a dialog of its own.}
    difference {The errors have the `-errorcode` `NONE`. Tk 8.6.16 gives codes such as `TK LOOKUP OPTION` and `TK LOOKUP DLG_TYPE`.}
    example {
        after 10 {event generate [focus] <Key-Return>}
        tk_messageBox -type yesno -message "Save the changes?"
    } yes -note {The timer presses Return on the focused button, the default `yes`.}
    example {
        after 10 {event generate [focus] <Key-Escape>}
        tk_messageBox -type yesno -message "Save the changes?"
    } no -note {Escape gives `no`, because the type has no `cancel` button.}
    error {tk_messageBox -text hi} {bad option "-text": must be -default, -detail, -icon, -message, -parent, -title, or -type} NONE
    error {tk_messageBox -message} {value for "-message" missing} NONE
    option -default {
        value NAME
        type string
        summary {The name of the button that has the focus at the start.}
        description {
            The name must be a button of `-type`. The default is the first button of the type.
        }
        example {
            after 10 {event generate [focus] <Key-Return>}
            tk_messageBox -type okcancel -default cancel -message "Delete the file?"
        } cancel
        error {tk_messageBox -type ok -default cancel} {bad -default value "cancel": must be abort, retry, ignore, ok, cancel, no, or yes} NONE
    }
    option -detail {
        value TEXT
        type string
        default {}
        summary {A second text under the message, in a smaller font.}
        description {
            The detail explains the message. An empty text shows no detail.
        }
        example {
            after 10 {
                set ::shown [winfo exists .__tk__messagebox.top.dtl]
                event generate [focus] <Key-Return>
            }
            tk_messageBox -message "The file changed." -detail "Another program wrote it."
            set ::shown
        } 1 -note {The drawn dialog has the detail in a label of its own.}
        noerrors {Any text is a detail.}
    }
    option -icon {
        value ICON
        type string
        default info
        summary {The icon at the left of the message.}
        description {
            The icon shows the kind of the message.
        }
        choice error {A fault that stopped an action.}
        choice info {A fact for the user.}
        choice question {A question for the user.}
        choice warning {A risk that the user must know.}
        example {
            after 10 {event generate [focus] <Key-Return>}
            tk_messageBox -icon warning -message "The disk is almost full."
        } ok
        error {tk_messageBox -icon stop} {bad -icon value "stop": must be error, info, question, or warning} NONE
    }
    option -message {
        value TEXT
        type string
        default {}
        summary {The main text of the dialog.}
        description {
            The text breaks into lines at a width of 320 pixels in the drawn dialog. A newline in the text starts a new line.
        }
        example {
            after 10 {event generate [focus] <Key-Return>}
            tk_messageBox -message "Done."
        } ok
        error {tk_messageBox -message} {value for "-message" missing} NONE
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
            toplevel .doc
            after 10 {event generate [focus] <Key-Return>}
            tk_messageBox -parent .doc -message "Saved."
        } ok
        error {tk_messageBox -parent .nope} {bad window path name ".nope"} NONE
    }
    option -title {
        value TEXT
        type string
        default {}
        summary {The title of the window of the dialog.}
        description {
            The drawn dialog shows the title in the bar of its toplevel, and in the web build at the top of its frame.
        }
        example {
            after 10 {
                set ::title [wm title .__tk__messagebox]
                event generate [focus] <Key-Return>
            }
            tk_messageBox -title Editor -message "Saved."
            set ::title
        } Editor
        noerrors {Any text is a title.}
    }
    option -type {
        value TYPE
        type string
        default ok
        summary {The set of buttons.}
        description {
            Each type has its buttons in this order, from the left.
        }
        choice abortretryignore {The buttons `abort`, `retry`, and `ignore`.}
        choice ok {The button `ok`.}
        choice okcancel {The buttons `ok` and `cancel`.}
        choice retrycancel {The buttons `retry` and `cancel`.}
        choice yesno {The buttons `yes` and `no`.}
        choice yesnocancel {The buttons `yes`, `no`, and `cancel`.}
        example {
            after 10 {event generate [focus] <Key-Escape>}
            tk_messageBox -type yesnocancel -message "Save the changes?"
        } cancel
        error {tk_messageBox -type maybe} {bad -type value "maybe": must be abortretryignore, ok, okcancel, retrycancel, yesno, or yesnocancel} NONE
    }
}
