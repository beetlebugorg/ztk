# The reference of the command event. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command event {
    area events
    kind command
    since 1.0.0-beta.1
    synopsis {event SUBCOMMAND ?ARG ...?}
    summary {Defines virtual events, and sends events to widgets from a script.}
    description {
        A virtual event has a name in double angle brackets, such as `<<Save>>`, and one or more physical sequences. When a physical sequence occurs in a widget, a binding of the virtual event on a tag of the widget runs, as `bind` describes. A widget can also get a virtual event from `event generate` alone, with no sequence.

        `event generate` sends an event to a widget at once, as if it came from the platform. A test drives the bindings of a widget with it, also in `ztk --headless`.
    }
    see {{event generate} {event add} bind bindtags}
    difference {The errors of `event` have the `-errorcode` `NONE`, except the errors of the count of arguments and of an integer. Tk 8.6.16 gives a code such as `TK EVENT KEYSYM`.}
    difference {The subcommands need their full names. Tk 8.6.16 accepts a unique short form, such as `i` for `info`.}
    difference {ztk defines no standard virtual events, such as `<<Copy>>` or `<<SelectAll>>`, so `event info` lists only the virtual events of the script. Tk 8.6.16 defines more than 30 of them.}
    difference {Some messages of a wrong count of arguments differ: `event option ?arg1 arg2 ...?`, `event add <<virtual>> sequence ?sequence ...?`, and `event info ?<<virtual>>?`. Tk 8.6.16 gives `event option ?arg?`, `event add virtual sequence ?sequence ...?`, and `event info ?virtual?`.}
    difference {`event generate` does not have the options `-above`, `-borderwidth`, `-count`, `-detail`, `-focus`, `-mode`, `-override`, `-place`, `-root`, `-sendevent`, `-serial`, `-subwindow`, `-warp`, and `-window`. Each one gives the error `event generate option "OPTION" is not supported in this stage`.}
    difference {`event generate -when` has only `now`. Tk 8.6.16 also puts the event in the queue with `head`, `mark`, or `tail`.}
    difference {`-x`, `-y`, `-rootx`, `-rooty`, `-width`, and `-height` of `event generate` need an integer. Tk 8.6.16 accepts a screen distance, such as `1c`.}
    difference {`-delta` of `event generate` accepts a fraction. Tk 8.6.16 needs an integer.}
    difference {`-keysym` of `event generate` gives no error for an unknown key name. Tk 8.6.16 gives `unknown keysym "NAME"`.}
    example {
        frame .f -width 20 -height 20
        pack .f
        update
        event add <<Go>> <Key-F5>
        bind .f <<Go>> {set ::go 1}
        focus .f
        event generate .f <Key-F5>
        set go
    } 1 -note {The key F5 is a sequence of `<<Go>>`, so the binding of `<<Go>>` runs.}
    error {event} {wrong # args: should be "event option ?arg1 arg2 ...?"} {TCL WRONGARGS}
    error {event bogus} {bad option "bogus": must be add, delete, generate, or info} NONE

    subcommand add {
        synopsis {event add VIRTUAL SEQUENCE ?SEQUENCE ...?}
        summary {Adds physical sequences to a virtual event.}
        description {
            VIRTUAL is a name such as `<<Copy>>`. Each SEQUENCE is a sequence of `bind`, and cannot be a virtual event. The virtual event keeps the sequences that it has.
        }
        returns {An empty string.}
        see {{event delete} {event info}}
        example {
            event add <<Copy2>> <Control-Key-c> <Key-F5>
            event add <<Copy2>> <1>
            event info <<Copy2>>
        } {<Control-Key-c> <Key-F5> <Button-1>}
        error {event add <<A>>} {wrong # args: should be "event add <<virtual>> sequence ?sequence ...?"} {TCL WRONGARGS}
        error {event add A <1>} {virtual event "A" is badly formed} NONE
        error {event add <<A>> <<B>>} {virtual event not allowed in definition of another virtual event} NONE
        error {event add <<A>> <Bad>} {bad event type or keysym "Bad"} NONE
    }

    subcommand delete {
        synopsis {event delete VIRTUAL ?SEQUENCE ...?}
        summary {Removes sequences from a virtual event, or removes the virtual event.}
        description {
            With SEQUENCE, removes each SEQUENCE from VIRTUAL. With no SEQUENCE, removes each sequence of VIRTUAL. A sequence or a virtual event that is not defined gives no error. The bindings of VIRTUAL stay, and `event generate` still runs them.
        }
        returns {An empty string.}
        see {{event add}}
        example {
            event add <<Cut2>> <Control-Key-x> <Key-F6>
            event delete <<Cut2>> <Key-F6>
            event info <<Cut2>>
        } <Control-Key-x>
        example {
            event delete <<Cut2>>
            event info <<Cut2>>
        } {}
        error {event delete} {wrong # args: should be "event delete virtual ?sequence ...?"} NONE
    }

    subcommand info {
        synopsis {event info ?VIRTUAL?}
        summary {Gives the virtual events, or the sequences of one virtual event.}
        description {
            With no VIRTUAL, gives the names of the virtual events that have a sequence. With VIRTUAL, gives its sequences in the form of `bind`, so `<1>` is `<Button-1>`. A virtual event with no sequence gives an empty list.
        }
        returns {A list of names or of sequences.}
        see {{event add}}
        example {
            event add <<Open2>> <Control-Key-o>
            expr {"<<Open2>>" in [event info]}
        } 1
        example {event info <<Nope>>} {}
        error {event info x} {virtual event "x" is badly formed} NONE
        error {event info a b} {wrong # args: should be "event info ?<<virtual>>?"} {TCL WRONGARGS}
    }

    subcommand generate {
        synopsis {event generate WINDOW EVENT ?OPTION VALUE ...?}
        summary {Sends one event to a widget at once, and runs its bindings.}
        description {
            EVENT is one event of `bind`, such as `<Button-1>`, `<Key-a>`, or `<<Save>>`, with no `Double`, `Triple`, or `Quadruple`. The options give the fields of the event, which the `%` fields of a binding show. A key event goes to the focus widget, as a key of the keyboard does. The bindings run before `event generate` returns.
        }
        returns {An empty string.}
        see {bind focus}
        example {
            frame .gf -width 20 -height 20
            pack .gf
            update
            bind .gf <Button-1> {set ::hit %x,%y}
            event generate .gf <Button-1> -x 3 -y 4
            set hit
        } 3,4
        error {event generate .gf} {wrong # args: should be "event generate window event ?-option value ...?"} NONE
        error {event generate .nope <1>} {bad window path name ".nope"} NONE
        error {event generate .gf <1><2>} {only one event specification allowed} NONE
        error {event generate .gf <Double-1>} {Double, Triple, or Quadruple modifier not allowed} NONE
        error {event generate .gf <1> -x} {value for "-x" missing} NONE
        error {event generate .gf <1> -count 1} {event generate option "-count" is not supported in this stage} NONE -note {Each option of Tk that ztk does not have gives this error.}
        option -button {
            value N
            type integer
            default {the button of EVENT}
            summary {The button number of a button event, for `%b`.}
            description {
                Sets the button of a `<ButtonPress>` or `<ButtonRelease>` event with no button in EVENT.
            }
            example {
                bind .gf <ButtonPress> {set ::btn %b}
                event generate .gf <ButtonPress> -button 3
                set btn
            } 3
            error {event generate .gf <1> -button x} {expected integer but got "x"} {TCL VALUE NUMBER}
        }
        option -data {
            value TEXT
            type string
            default {}
            summary {The data of a virtual event, for `%d`.}
            description {
                Any string. A binding of the virtual event gets it in `%d`.
            }
            noerrors {Each string is valid data.}
            example {
                bind .gf <<Saved>> {set ::file %d}
                event generate .gf <<Saved>> -data report.txt
                set file
            } report.txt
        }
        option -delta {
            value NUMBER
            type number
            default 0
            summary {The distance of a `MouseWheel` event, for `%D`.}
            description {
                A positive value is a turn away from the user. ztk accepts a fraction for a precise touchpad.
            }
            example {
                bind .gf <MouseWheel> {set ::d %D}
                event generate .gf <MouseWheel> -delta 120
                set d
            } 120
            error {event generate .gf <MouseWheel> -delta x} {expected integer but got "x"} NONE
        }
        option -height {
            value N
            type integer
            default 0
            summary {The height of a `Configure` event, for `%h`.}
            description {Sets the field of the event. The widget keeps its size.}
            example {
                bind .gf <Configure> {set ::cf %wx%h}
                event generate .gf <Configure> -width 77 -height 5
                set cf
            } 77x5
            error {event generate .gf <Configure> -height x} {expected integer but got "x"} {TCL VALUE NUMBER}
        }
        option -keycode {
            value N
            type integer
            default 0
            summary {The key code of a key event, for `%k`.}
            description {A number of the platform for the physical key.}
            example {
                bind .gf <KeyPress> {set ::code %k}
                focus .gf
                event generate .gf <KeyPress> -keycode 38
                set code
            } 38
            error {event generate .gf <KeyPress> -keycode x} {expected integer but got "x"} {TCL VALUE NUMBER}
        }
        option -keysym {
            value NAME
            type {key name}
            default {the key of EVENT}
            summary {The key name of a key event, for `%K`.}
            description {
                A key name such as `Return` or `a`. A name that ztk does not know uses the first character of NAME, or no key for an empty NAME.
            }
            noerrors {ztk gives no error for a key name that it does not know.}
            example {
                bind .gf <KeyPress> {set ::key %K}
                focus .gf
                event generate .gf <KeyPress> -keysym Return
                set key
            } Return
        }
        option -rootx {
            value N
            type integer
            default 0
            summary {The x position on the screen, for `%X`.}
            description {Sets the field of the event, with no effect on `%x`.}
            example {
                bind .gf <ButtonRelease> {set ::root %X,%Y}
                event generate .gf <ButtonRelease-1> -rootx 5 -rooty 6
                set root
            } 5,6
            error {event generate .gf <1> -rootx x} {expected integer but got "x"} {TCL VALUE NUMBER}
        }
        option -rooty {
            value N
            type integer
            default 0
            summary {The y position on the screen, for `%Y`.}
            description {Sets the field of the event, with no effect on `%y`.}
            example {
                bind .gf <ButtonRelease-2> {set ::ry %Y}
                event generate .gf <ButtonRelease-2> -rooty 9
                set ry
            } 9
            error {event generate .gf <1> -rooty x} {expected integer but got "x"} {TCL VALUE NUMBER}
        }
        option -state {
            value N
            type integer
            default {the modifiers of EVENT}
            summary {The state of the modifiers and the buttons, for `%s`.}
            description {
                The bits of X11: 1 is Shift, 4 is Control, 8 is Mod1, and 256 is button 1. A binding with a modifier, such as `<B1-Motion>`, matches an event with that bit.
            }
            example {
                bind .gf <B1-Motion> {set ::drag %s}
                event generate .gf <Motion> -state 256
                set drag
            } 256
            error {event generate .gf <1> -state x} {expected integer but got "x"} {TCL VALUE NUMBER}
        }
        option -time {
            value MS
            type integer
            default 0
            summary {The time of the event in milliseconds, for `%t`.}
            description {Sets the field of the event.}
            example {
                bind .gf <ButtonRelease-3> {set ::t %t}
                event generate .gf <ButtonRelease-3> -time 99
                set t
            } 99
            error {event generate .gf <1> -time x} {expected integer but got "x"} {TCL VALUE NUMBER}
        }
        option -warp {
            since 1.0.0-beta.10
            value BOOLEAN
            type boolean
            default 0
            summary {Moves the pointer that ztk reports to the place of the event.}
            description {
                With a true value, after the bindings of a `Motion`, `ButtonPress`, or `ButtonRelease` event, the pointer of `winfo pointerxy` goes to `-x` and `-y` of the window, in the coordinates of `winfo rootx` and `winfo rooty`. With the window `{}`, it goes to `-x` and `-y` of the screen, and no window gets the event. The pointer of the system stays where it is: a script moves only the pointer that ztk reports, and the move makes no `Enter` or `Leave` event.
            }
            example {
                event generate {} <Motion> -x 20 -y 30 -warp 1
                winfo pointerxy .
            } {20 30}
            error {event generate .gf <Motion> -warp maybe} {expected boolean value but got "maybe"} NONE
        }
        option -when {
            value WHEN
            type string
            default now
            summary {When the event goes to the widget.}
            description {
                ztk has only `now`, which runs the bindings before `event generate` returns. `head`, `mark`, and `tail` of Tk give an error.
            }
            values {now}
            example {
                event generate .gf <1> -when now
            } {}
            error {event generate .gf <1> -when tail} {event generate option "-when tail" is not supported in this stage} NONE
            error {event generate .gf <1> -when soon} {bad -when value "soon": must be now, head, mark, or tail} NONE
        }
        option -width {
            value N
            type integer
            default 0
            summary {The width of a `Configure` event, for `%w`.}
            description {Sets the field of the event. The widget keeps its size.}
            example {
                bind .gf <Configure> {set ::cw %w}
                event generate .gf <Configure> -width 40
                list $cw [winfo width .gf]
            } {40 20}
            error {event generate .gf <Configure> -width x} {expected integer but got "x"} {TCL VALUE NUMBER}
        }
        option -x {
            value N
            type integer
            default 0
            summary {The x position of the pointer in the widget, for `%x`.}
            description {An integer count of pixels from the left edge of WINDOW.}
            example {
                bind .gf <Motion> {set ::mx %x}
                event generate .gf <Motion> -x 7
                set mx
            } 7
            error {event generate .gf <1> -x a} {expected integer but got "a"} {TCL VALUE NUMBER}
        }
        option -y {
            value N
            type integer
            default 0
            summary {The y position of the pointer in the widget, for `%y`.}
            description {An integer count of pixels from the top edge of WINDOW.}
            example {
                bind .gf <Motion> {set ::my %y}
                event generate .gf <Motion> -y 8
                set my
            } 8
            error {event generate .gf <1> -y a} {expected integer but got "a"} {TCL VALUE NUMBER}
        }
    }
}
