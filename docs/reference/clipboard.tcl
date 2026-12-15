# The reference of the command clipboard. The format is the format of
# ztcl (docs/dev/reference-format.md in the ztcl repository).

command clipboard {
    area events
    kind command
    since 1.0.0-beta.1
    synopsis {clipboard SUBCOMMAND ?ARG ...?}
    summary {Puts text on the clipboard and reads it back.}
    description {
        The clipboard of the app keeps data of one or more types. Each type has a name, such as `STRING`, and a string of data. `clipboard clear` empties it, `clipboard append` adds data to a type, and `clipboard get` gives the data of a type.

        After each change, the data of the type `STRING` goes to the clipboard of the system through the backend, so another program can paste it. `clipboard get` of `STRING` or `UTF8_STRING` gives the text of the system clipboard when another program put text there last. The data of the other types stays in the app.

        In the web build, an app that runs from a URL has a clipboard of its own: its data stays in the app and does not go to the clipboard of the browser. The headless backend keeps the data in the app.

        A subcommand can have a short form of two or more letters, such as `clipboard ap` for `clipboard append`.
    }
    difference {A subcommand of one letter, such as `clipboard a`, is an error. Tk 8.6.16 accepts each unique short form, also of one letter.}
    difference {Some errors still have the `-errorcode` `NONE`, except a wrong count of arguments. Tk 8.6.16 gives codes such as `TCL LOOKUP INDEX option` and `TK LOOKUP WINDOW`.}
    see {{clipboard append} {clipboard get} {clipboard clear}}
    example {
        clipboard clear
        clipboard append "Hello, world"
        clipboard get
    } {Hello, world}
    error {clipboard} {wrong # args: should be "clipboard option ?arg ...?"} {TCL WRONGARGS}
    error {clipboard copy x} {bad option "copy": must be append, clear, or get} {TCL LOOKUP INDEX option copy}

    subcommand append {
        synopsis {clipboard append ?-displayof WINDOW? ?-format FORMAT? ?-type TYPE? ?--? DATA}
        summary {Adds data to the end of the data of a type on the clipboard.}
        description {
            Adds DATA to the end of the data of TYPE, `STRING` by default. Each call adds to the data of the earlier calls, so a script calls `clipboard clear` first to replace the text. Then the text of the type `STRING` goes to the clipboard of the system.

            The options come before DATA. The word `--` ends the options, so DATA can start with a `-`.
        }
        returns {An empty string.}
        see {{clipboard clear} {clipboard get}}
        example {
            clipboard clear
            clipboard append one
            clipboard append " two"
            clipboard get
        } {one two}
        example {
            clipboard clear
            clipboard append -- -5
            clipboard get
        } -5
        error {clipboard append} {wrong # args: should be "clipboard append ?-option value ...? data"} {TCL WRONGARGS}
        error {clipboard append a b} {wrong # args: should be "clipboard append ?-option value ...? data"} {TCL WRONGARGS}
        error {clipboard append -size 1 x} {bad option "-size": must be -displayof, -format, or -type} {TCL LOOKUP INDEX option -size}
        option -displayof {
            value WINDOW
            type window
            summary {A window of the display whose clipboard gets the data.}
            description {
                ztk has one clipboard for each app, so the window only has to exist.
            }
            example {
                clipboard clear
                clipboard append -displayof . text
                clipboard get
            } text
            error {clipboard append -displayof .nope x} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
        }
        option -format {
            value FORMAT
            type string
            default STRING
            summary {The format of the data for the X selection protocol.}
            description {
                In Tk on X11, the format tells how another program reads the data, such as `STRING` or `ATOM`. ztk accepts any value and stores the data as text, so the option has no effect.
            }
            example {
                clipboard clear
                clipboard append -format ATOM x
                clipboard get
            } x
            noerrors {ztk accepts any format.}
        }
        option -type {
            value TYPE
            type string
            default STRING
            summary {The type of the data, such as `STRING`.}
            description {
                A type keeps its own data. Only the data of `STRING` goes to the clipboard of the system. A script can put data of its own type, such as `text/html`, and read it back with `clipboard get -type`.
            }
            example {
                clipboard clear
                clipboard append plain
                clipboard append -type text/html <b>bold</b>
                list [clipboard get] [clipboard get -type text/html]
            } {plain <b>bold</b>}
            example {
                clipboard clear
                clipboard append -type
                clipboard get
            } -type -note {The last word is DATA, also when it looks like an option.}
            noerrors {ztk accepts any name of a type.}
        }
    }

    subcommand clear {
        synopsis {clipboard clear ?-displayof WINDOW?}
        summary {Empties the clipboard.}
        description {
            Removes the data of each type, and makes the app the owner of the clipboard. The clipboard of the system gets an empty text.
        }
        returns {An empty string.}
        see {{clipboard append}}
        example {
            clipboard append x
            clipboard clear
            catch {clipboard get}
        } 1
        error {clipboard clear now} {wrong # args: should be "clipboard clear ?-displayof window?"} {TCL WRONGARGS}
        option -displayof {
            value WINDOW
            type window
            summary {A window of the display whose clipboard is emptied.}
            description {
                ztk has one clipboard for each app, so the window only has to exist.
            }
            example {clipboard clear -displayof .} {}
            error {clipboard clear -displayof .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
        }
    }

    subcommand get {
        synopsis {clipboard get ?-displayof WINDOW? ?-type TYPE?}
        summary {Gives the data of a type on the clipboard.}
        description {
            Gives the data of TYPE, `STRING` by default. For `STRING` and `UTF8_STRING`, the text comes from the clipboard of the system when another program put text there after the last change of the app. A type with no data is an error, so a script that pastes can test the result with `catch`.
        }
        returns {The data of the type.}
        see {{clipboard append}}
        example {
            clipboard clear
            clipboard append abc
            clipboard get
        } abc
        error {
            clipboard clear
            clipboard get
        } {CLIPBOARD selection doesn't exist or form "STRING" not defined} NONE
        error {clipboard get -format STRING} {bad option "-format": must be -displayof or -type} {TCL LOOKUP INDEX option -format}
        option -displayof {
            value WINDOW
            type window
            summary {A window of the display whose clipboard gives the data.}
            description {
                ztk has one clipboard for each app, so the window only has to exist.
            }
            example {
                clipboard clear
                clipboard append z
                clipboard get -displayof .
            } z
            error {clipboard get -displayof .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
        }
        option -type {
            value TYPE
            type string
            default STRING
            summary {The type of the data to give.}
            description {
                The name of a type that `clipboard append -type` filled.
            }
            example {
                clipboard clear
                clipboard append -type FOO bar
                clipboard get -type FOO
            } bar
            error {
                clipboard clear
                clipboard get -type FOO
            } {CLIPBOARD selection doesn't exist or form "FOO" not defined} NONE
            error {clipboard get -type} {value for "-type" missing} {TK VALUE_MISSING}
        }
    }
}
