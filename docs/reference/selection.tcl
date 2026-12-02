# The reference of the command selection. The format is the format of
# ztcl (docs/dev/reference-format.md in the ztcl repository).

command selection {
    area widgets
    kind command
    since 1.0.0-beta.1
    synopsis {selection SUBCOMMAND ?ARG ...?}
    summary {Gives a selection an owner window and a handler, and reads the data of a selection.}
    description {
        A selection has a name, such as `PRIMARY` or `CLIPBOARD`. One window of the app can own each selection. The owner gives the data of the selection through a handler: a script that `selection handle` sets for the owner and a type, such as `STRING`. `selection get` runs the handler of the owner and gives its result.

        The selections of ztk are in the app. ztk does not exchange the selection `PRIMARY` with other programs, as X11 does. The selection `CLIPBOARD` with no owner gives the text of [`clipboard`](cmd:clipboard).

        The entry, the text, and the listbox do not take the selection `PRIMARY` when the user selects text in them. A script reads the selected text of such a widget with the commands of the widget.
    }
    difference {A widget with `-exportselection 1` does not own `PRIMARY` when the user or the script selects text in it, and `selection get` does not give that text. In Tk 8.6.16 on X11, the widget owns `PRIMARY`, and `selection own` gives the widget.}
    difference {A subcommand needs its full name: `selection o` is an error. Tk 8.6.16 accepts a unique short form.}
    difference {The errors have the `-errorcode` `NONE`, except a wrong count of arguments. Tk 8.6.16 gives codes such as `TCL LOOKUP INDEX option` and `TK SELECTION NONE`.}
    see {{selection own} {selection handle} {selection get} clipboard}
    example {
        frame .f
        proc give {offset max} {
            string range "selected text" $offset [expr {$offset + $max - 1}]
        }
        selection handle .f give
        selection own .f
        selection get
    } {selected text}
    error {selection} {wrong # args: should be "selection sub ?arg ...?"} {TCL WRONGARGS}
    error {selection exists} {bad option "exists": must be clear, get, handle, or own} NONE

    subcommand own {
        synopsis {selection own ?-displayof WINDOW? ?-selection NAME?}
        synopsis {selection own ?-command SCRIPT? ?-selection NAME? WINDOW}
        summary {Gives the owner of a selection, or makes a window the owner.}
        description {
            With no WINDOW, gives the window that owns the selection, or an empty string when no window of the app owns it. A deleted window is no owner.

            With WINDOW, makes WINDOW the owner. When another window owned the selection and set `-command`, its script runs first at the global level. ztk does not check that WINDOW exists.
        }
        returns {The owner window, or an empty string.}
        see {{selection clear} {selection handle}}
        example {
            frame .o
            selection own .o
            selection own
        } .o
        example {
            frame .o2
            selection own .o2
            destroy .o2
            selection own
        } {}
        error {selection own -cmd x .} {bad option "-cmd": must be -command, -displayof, or -selection} NONE
        option -command {
            value SCRIPT
            type script
            default {}
            summary {A script that runs when the window loses the selection.}
            description {
                The script runs at the global level when another window takes the selection, or when `selection clear` clears it.
            }
            example {
                frame .c1
                frame .c2
                set lost 0
                selection own -command {set lost 1} .c1
                selection own .c2
                set lost
            } 1
            noerrors {Any text is a script. An error of the script is the error of the command that took the selection.}
        }
        option -displayof {
            value WINDOW
            type window
            summary {A window of the display of the selection.}
            description {
                ztk has one display for each app, so the value has no effect. ztk does not check that WINDOW exists.
            }
            example {
                frame .d1
                selection own .d1
                selection own -displayof .
            } .d1
            noerrors {ztk accepts any value of `-displayof`.}
        }
        option -selection {
            value NAME
            type string
            default PRIMARY
            summary {The name of the selection, such as `PRIMARY` or `CLIPBOARD`.}
            description {
                Each name has its own owner. A short form such as `-s` works.
            }
            example {
                selection clear
                frame .s1
                selection own -selection CLIPBOARD .s1
                list [selection own -selection CLIPBOARD] [selection own]
            } {.s1 {}}
            noerrors {Any name is a selection.}
        }
    }

    subcommand clear {
        synopsis {selection clear ?-displayof WINDOW? ?-selection NAME?}
        summary {Removes the owner of a selection.}
        description {
            The selection has no owner after the command. When the owner set `-command` with `selection own`, its script runs at the global level. A selection with no owner stays as it is.
        }
        returns {An empty string.}
        see {{selection own}}
        example {
            frame .k
            set gone 0
            selection own -command {set gone 1} .k
            selection clear
            list [selection own] $gone
        } {{} 1}
        error {selection clear -foo 1} {bad option "-foo": must be -displayof, or -selection} NONE
        option -displayof {
            value WINDOW
            type window
            summary {A window of the display of the selection.}
            description {
                ztk has one display for each app, so the value has no effect. ztk does not check that WINDOW exists.
            }
            example {selection clear -displayof .} {}
            noerrors {ztk accepts any value of `-displayof`.}
        }
        option -selection {
            value NAME
            type string
            default PRIMARY
            summary {The name of the selection to clear.}
            description {
                The owners of the other selections stay.
            }
            example {
                frame .k2
                selection own .k2
                selection own -selection CLIPBOARD .k2
                selection clear -selection CLIPBOARD
                list [selection own] [selection own -selection CLIPBOARD]
            } {.k2 {}}
            noerrors {Any name is a selection.}
        }
    }

    subcommand handle {
        synopsis {selection handle ?-format FORMAT? ?-selection NAME? ?-type TYPE? WINDOW SCRIPT}
        summary {Sets the script that gives the data of a selection that a window owns.}
        description {
            When WINDOW owns the selection and `selection get` asks for TYPE, the SCRIPT runs at the global level with two words appended: the offset of the first character, and the most characters to give. The result of the script is the data from that offset. A result as long as the most characters makes `selection get` call the script again at the next offset, so a long text comes in parts of 4,000 characters.

            An empty SCRIPT removes the handler. The handler stays when the window loses the selection.
        }
        returns {An empty string.}
        see {{selection get} {selection own}}
        example {
            frame .h
            proc part {offset max} {
                string range [string repeat ab 3000] $offset [expr {$offset + $max - 1}]
            }
            selection handle .h part
            selection own .h
            string length [selection get]
        } 6000
        error {selection handle -foo 1 . x} {bad option "-foo": must be -format, -selection, or -type} NONE
        option -format {
            value FORMAT
            type string
            default STRING
            summary {The format of the data for the X selection protocol.}
            description {
                ztk does not give the selection to other programs, so the value has no effect.
            }
            example {
                frame .h2
                selection handle -format ATOM .h2 {list x}
            } {}
            noerrors {ztk accepts any format.}
        }
        option -selection {
            value NAME
            type string
            default PRIMARY
            summary {The name of the selection that the handler is for.}
            description {
                A window can have one handler for each selection and type.
            }
            example {
                frame .h3
                selection handle -selection CLIPBOARD .h3 list
                selection own -selection CLIPBOARD .h3
                selection get -selection CLIPBOARD
            } {0 4000} -note {The handler `list` gives its two words: the offset and the most characters.}
            noerrors {Any name is a selection.}
        }
        option -type {
            value TYPE
            type string
            default STRING
            summary {The type of data that the handler gives.}
            description {
                `selection get -type` runs the handler of that type. A get of `STRING` uses the handler of `STRING` and then the handler of `UTF8_STRING`.
            }
            example {
                frame .h4
                selection handle -type UTF8_STRING .h4 list
                selection own .h4
                selection get
            } {0 4000}
            noerrors {Any name is a type.}
        }
    }

    subcommand get {
        synopsis {selection get ?-displayof WINDOW? ?-selection NAME? ?-type TYPE?}
        summary {Gives the data of a selection.}
        description {
            Runs the handler of the owner for TYPE, and gives the data. For the type `STRING`, a handler of `UTF8_STRING` also works. The selection `CLIPBOARD` with no owner or with no handler gives the text of the clipboard.

            A selection with no owner, or an owner with no handler of the type, is an error.
        }
        returns {The data of the selection.}
        see {{selection handle} {clipboard get}}
        example {
            clipboard clear
            clipboard append copied
            selection get -selection CLIPBOARD
        } copied
        error {
            selection clear
            selection get
        } {PRIMARY selection doesn't exist or form "STRING" not defined} NONE
        error {selection get -foo 1} {bad option "-foo": must be -displayof, -selection, or -type} NONE
        option -displayof {
            value WINDOW
            type window
            summary {A window of the display of the selection.}
            description {
                ztk has one display for each app, so the value has no effect.
            }
            example {
                frame .g1
                selection handle .g1 list
                selection own .g1
                selection get -displayof .
            } {0 4000}
            noerrors {ztk accepts any value of `-displayof`.}
        }
        option -selection {
            value NAME
            type string
            default PRIMARY
            summary {The name of the selection to read.}
            description {
                `CLIPBOARD` gives the text of the clipboard when no window owns it.
            }
            example {
                clipboard clear
                clipboard append text
                selection get -selection CLIPBOARD
            } text
            error {selection get -selection SECONDARY} {SECONDARY selection doesn't exist or form "STRING" not defined} NONE
        }
        option -type {
            value TYPE
            type string
            default STRING
            summary {The type of the data to read.}
            description {
                The owner needs a handler of this type.
            }
            example {
                frame .g2
                selection handle -type MYTYPE .g2 list
                selection own .g2
                selection get -type MYTYPE
            } {0 4000}
            error {
                frame .g3
                selection own .g3
                selection get -type MYTYPE
            } {PRIMARY selection doesn't exist or form "MYTYPE" not defined} NONE
        }
    }
}
