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
    difference {Some errors of `event` still have the `-errorcode` `NONE`, except the errors of the count of arguments and of an integer. Tk 8.6.16 gives a code such as `TK EVENT KEYSYM`.}
    difference {ztk defines no standard virtual events, such as `<<Copy>>` or `<<SelectAll>>`, so `event info` lists only the virtual events of the script. Tk 8.6.16 defines more than 30 of them.}
    difference {`-delta` of `event generate` accepts a fraction. Tk 8.6.16 needs an integer.}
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
    error {event} {wrong # args: should be "event option ?arg?"} {TCL WRONGARGS}
    error {event bogus} {bad option "bogus": must be add, delete, generate, or info} {TCL LOOKUP INDEX option bogus}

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
        error {event add <<A>>} {wrong # args: should be "event add virtual sequence ?sequence ...?"} {TCL WRONGARGS}
        error {event add A <1>} {virtual event "A" is badly formed} {TK EVENT VIRTUAL MALFORMED}
        error {event add <<A>> <<B>>} {virtual event not allowed in definition of another virtual event} NONE
        error {event add <<A>> <Bad>} {bad event type or keysym "Bad"} {TK EVENT KEYSYM}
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
        error {event delete} {wrong # args: should be "event delete virtual ?sequence ...?"} {TCL WRONGARGS}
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
        error {event info x} {virtual event "x" is badly formed} {TK EVENT VIRTUAL MALFORMED}
        error {event info a b} {wrong # args: should be "event info ?virtual?"} {TCL WRONGARGS}
    }

    subcommand generate {
        synopsis {event generate WINDOW EVENT ?OPTION VALUE ...?}
        summary {Sends one event to a widget at once, and runs its bindings.}
        description {
            EVENT is one event of `bind`, such as `<Button-1>`, `<Key-a>`, or `<<Save>>`, with no `Double`, `Triple`, or `Quadruple`. The options give the fields of the event, which the `%` fields of a binding show. A key event goes to the focus widget, as a key of the keyboard does, and to no widget while the app has no focus widget. As in Tk, an event for a widget that has no window yet is dropped: a widget gets its window at its first map, from `winfo id`, or from a grab, and a ttk widget at its creation. So a script maps the widget with `pack` and `update`, and sets the focus with `focus`, before it sends an event. The bindings run before `event generate` returns.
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
        error {event generate .gf} {wrong # args: should be "event generate window event ?-option value ...?"} {TCL WRONGARGS}
        error {event generate .nope <1>} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
        error {event generate .gf <1><2>} {only one event specification allowed} NONE
        error {event generate .gf <Double-1>} {Double, Triple, or Quadruple modifier not allowed} NONE
        error {event generate .gf <1> -x} {value for "-x" missing} {TK VALUE_MISSING}
        error {event generate .gf <Key> -button 1} {<Key> event doesn't accept "-button" option} NONE -note {Each option is for the event types of Tk, such as `-button` for a button event.}
        error {event generate zzz <1>} {bad window name/identifier "zzz"} NONE -note {WINDOW is a path name or an id of `winfo id`.}
        option -above {
            value WINDOW
            type window
            default {}
            summary {The window above, of a `Configure` event, for `%a`.}
            description {A path name or an id of `winfo id`. `%a` gives its id.}
            example {
                bind .gf <Configure> {set ::above %a}
                event generate .gf <Configure> -above .gf
                expr {$above eq [winfo id .gf]}
            } 1
            error {event generate .gf <Configure> -above .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
        }
        option -borderwidth {
            value N
            type {screen distance}
            default {}
            summary {The border width of a `Configure` event, for `%B`.}
            description {Sets the field of the event. The widget keeps its border.}
            example {
                bind .gf <Configure> {set ::bw %B}
                event generate .gf <Configure> -borderwidth 3
                set bw
            } 3
            error {event generate .gf <Configure> -borderwidth x} {bad screen distance "x"} NONE -tcl 8.6
            error {event generate .gf <Configure> -borderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
        }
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
        option -count {
            value N
            type integer
            default {}
            summary {The count of an `Expose` event, for `%c`.}
            description {Sets the field of the event.}
            example {
                bind .gf <Expose> {set ::cnt %c}
                event generate .gf <Expose> -count 2
                set cnt
            } 2
            error {event generate .gf <Expose> -count x} {expected integer but got "x"} {TCL VALUE NUMBER}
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
            error {event generate .gf <MouseWheel> -delta x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
            error {event generate .gf <MouseWheel> -delta x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
        }
        option -detail {
            value DETAIL
            type string
            default {}
            summary {The detail of an `Enter`, `Leave`, `FocusIn`, or `FocusOut` event, for `%d`.}
            description {One of `NotifyAncestor`, `NotifyVirtual`, `NotifyInferior`, `NotifyNonlinear`, `NotifyNonlinearVirtual`, `NotifyPointer`, `NotifyPointerRoot`, and `NotifyDetailNone`.}
            example {
                bind .gf <Enter> {set ::det %d}
                event generate .gf <Enter> -detail NotifyInferior
                set det
            } NotifyInferior
            error {event generate .gf <Enter> -detail x} {bad -detail value "x": must be NotifyAncestor, NotifyVirtual, NotifyInferior, NotifyNonlinear, NotifyNonlinearVirtual, NotifyPointer, NotifyPointerRoot, or NotifyDetailNone} NONE
        }
        option -focus {
            value BOOLEAN
            type boolean
            default 0
            summary {The focus flag of an `Enter` or `Leave` event, for `%f`.}
            description {Sets the field of the event.}
            example {
                bind .gf <Leave> {set ::foc %f}
                event generate .gf <Leave> -focus 1
                set foc
            } 1
            error {event generate .gf <Enter> -focus maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
        }
        option -height {
            value N
            type {screen distance}
            default 0
            summary {The height of a `Configure` or `Expose` event, for `%h`.}
            description {Sets the field of the event. The widget keeps its size.}
            example {
                bind .gf <Configure> {set ::cf %wx%h}
                event generate .gf <Configure> -width 77 -height 5
                set cf
            } 77x5
            error {event generate .gf <Configure> -height x} {bad screen distance "x"} NONE -tcl 8.6
            error {event generate .gf <Configure> -height x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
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
                A key name such as `Return` or `a`, or one character.
            }
            example {
                bind .gf <KeyPress> {set ::key %K}
                focus .gf
                event generate .gf <KeyPress> -keysym Return
                set key
            } Return
            error {event generate .gf <KeyPress> -keysym nokey} {unknown keysym "nokey"} {TK LOOKUP KEYSYM nokey}
        }
        option -mode {
            value MODE
            type string
            default {}
            summary {The mode of an `Enter`, `Leave`, `FocusIn`, or `FocusOut` event, for `%m`.}
            description {One of `NotifyNormal`, `NotifyGrab`, `NotifyUngrab`, and `NotifyWhileGrabbed`.}
            example {
                bind .gf <FocusIn> {set ::mode %m}
                event generate .gf <FocusIn> -mode NotifyGrab
                set mode
            } NotifyGrab
            error {event generate .gf <Enter> -mode x} {bad -mode value "x": must be NotifyNormal, NotifyGrab, NotifyUngrab, or NotifyWhileGrabbed} NONE
        }
        option -override {
            value BOOLEAN
            type boolean
            default {}
            summary {The override-redirect flag of a `Map`, `Reparent`, or `Configure` event, for `%o`.}
            description {Sets the field of the event.}
            example {
                bind .gf <Map> {set ::ovr %o}
                event generate .gf <Map> -override 1
                set ovr
            } 1
            error {event generate .gf <Map> -override maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
        }
        option -place {
            value PLACE
            type string
            default {}
            summary {The place of a `Circulate` event, for `%p`.}
            description {`PlaceOnTop` or `PlaceOnBottom`.}
            example {
                bind .gf <Circulate> {set ::pl %p}
                event generate .gf <Circulate> -place PlaceOnBottom
                set pl
            } PlaceOnBottom
            error {event generate .gf <Circulate> -place x} {bad -place value "x": must be PlaceOnTop, or PlaceOnBottom} NONE
        }
        option -root {
            value WINDOW
            type window
            default {}
            summary {The root window of a key, button, motion, or crossing event, for `%R`.}
            description {A path name or an id of `winfo id`. `%R` gives its id.}
            example {
                bind .gf <Motion> {set ::rt %R}
                event generate .gf <Motion> -root .
                expr {$rt eq [winfo id .]}
            } 1
            error {event generate .gf <Motion> -root zzz} {bad window name/identifier "zzz"} NONE
        }
        option -rootx {
            value N
            type {screen distance}
            default 0
            summary {The x position on the screen, for `%X`.}
            description {Sets the field of the event, with no effect on `%x`.}
            example {
                bind .gf <ButtonRelease> {set ::root %X,%Y}
                event generate .gf <ButtonRelease-1> -rootx 5 -rooty 6
                set root
            } 5,6
            error {event generate .gf <1> -rootx x} {bad screen distance "x"} NONE -tcl 8.6
            error {event generate .gf <1> -rootx x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
        }
        option -rooty {
            value N
            type {screen distance}
            default 0
            summary {The y position on the screen, for `%Y`.}
            description {Sets the field of the event, with no effect on `%y`.}
            example {
                bind .gf <ButtonRelease-2> {set ::ry %Y}
                event generate .gf <ButtonRelease-2> -rooty 9
                set ry
            } 9
            error {event generate .gf <1> -rooty x} {bad screen distance "x"} NONE -tcl 8.6
            error {event generate .gf <1> -rooty x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
        }
        option -sendevent {
            value BOOLEAN
            type boolean
            default 0
            summary {The send_event flag of the event, for `%E`.}
            description {Sets the field of the event, for each event type.}
            example {
                bind .gf <Motion> {set ::se %E}
                event generate .gf <Motion> -sendevent 1
                set se
            } 1
            error {event generate .gf <Motion> -sendevent maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
        }
        option -serial {
            value N
            type integer
            default {the next serial number}
            summary {The serial number of the event, for `%#`.}
            description {Sets the field of the event, for each event type.}
            example {
                bind .gf <Motion> {set ::ser %#}
                event generate .gf <Motion> -serial 42
                set ser
            } 42
            error {event generate .gf <Motion> -serial x} {expected integer but got "x"} {TCL VALUE NUMBER}
        }
        option -state {
            value N
            type integer
            default {the modifiers of EVENT}
            summary {The state of the modifiers and the buttons, for `%s`.}
            description {
                The bits of X11: 1 is Shift, 4 is Control, 8 is Mod1, and 256 is button 1. A binding with a modifier, such as `<B1-Motion>`, matches an event with that bit. For a `Visibility` event, the state is `VisibilityUnobscured`, `VisibilityPartiallyObscured`, or `VisibilityFullyObscured`.
            }
            example {
                bind .gf <B1-Motion> {set ::drag %s}
                event generate .gf <Motion> -state 256
                set drag
            } 256
            error {event generate .gf <1> -state x} {expected integer but got "x"} {TCL VALUE NUMBER}
        }
        option -subwindow {
            value WINDOW
            type window
            default {}
            summary {The subwindow of a key, button, motion, or crossing event, for `%S`.}
            description {A path name or an id of `winfo id`. `%S` gives its id.}
            example {
                bind .gf <Motion> {set ::sw %S}
                event generate .gf <Motion> -subwindow .gf
                expr {$sw eq [winfo id .gf]}
            } 1
            error {event generate .gf <Motion> -subwindow .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
        }
        option -time {
            value MS
            type integer
            default 0
            summary {The time of the event in milliseconds, for `%t`.}
            description {Sets the field of the event. `current` is the time of now.}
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
            error {event generate .gf <Motion> -warp maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
        }
        option -when {
            value WHEN
            type string
            default now
            summary {When the event goes to the widget.}
            description {
                `now` runs the bindings before `event generate` returns. `tail` puts the event at the end of the queue of the app, `head` at the front, and `mark` at the front but after the other events of `mark`. The next `update` or idle time gives the events of the queue, as the queue of Tcl does in Tk.
            }
            values {now head mark tail}
            example {
                set ::order {}
                bind .gf <Button-2> {lappend ::order %#}
                event generate .gf <Button-2> -when tail -serial 1
                event generate .gf <Button-2> -when head -serial 2
                lappend ::order now
                update
                set ::order
            } {now 2 1}
            error {event generate .gf <1> -when soon} {bad -when value "soon": must be now, head, mark, or tail} NONE
        }
        option -width {
            value N
            type {screen distance}
            default 0
            summary {The width of a `Configure` or `Expose` event, for `%w`.}
            description {Sets the field of the event. The widget keeps its size.}
            example {
                bind .gf <Configure> {set ::cw %w}
                event generate .gf <Configure> -width 40
                list $cw [winfo width .gf]
            } {40 20}
            error {event generate .gf <Configure> -width x} {bad screen distance "x"} NONE -tcl 8.6
            error {event generate .gf <Configure> -width x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
        }
        option -window {
            value WINDOW
            type window
            default WINDOW
            summary {The window of a `Map`, `Unmap`, `Configure`, `Reparent`, `Gravity`, `Circulate`, `Create`, or `Destroy` event.}
            description {A path name or an id of `winfo id`. ztk checks that the window exists. `%W` is the window that gets the event.}
            example {
                bind .gf <Unmap> {set ::uw %W}
                event generate .gf <Unmap> -window .gf
                set uw
            } .gf
            error {event generate .gf <Unmap> -window .nope} {bad window path name ".nope"} {TK LOOKUP WINDOW .nope}
        }
        option -x {
            value N
            type {screen distance}
            default 0
            summary {The x position of the pointer in the widget, for `%x`.}
            description {A screen distance from the left edge of WINDOW, such as `7` or `1c`.}
            example {
                bind .gf <Motion> {set ::mx %x}
                event generate .gf <Motion> -x 7
                set mx
            } 7
            error {event generate .gf <1> -x a} {bad screen distance "a"} NONE -tcl 8.6
            error {event generate .gf <1> -x a} {expected screen distance but got "a"} {TK VALUE PIXELS} -tcl 9.1
        }
        option -y {
            value N
            type {screen distance}
            default 0
            summary {The y position of the pointer in the widget, for `%y`.}
            description {A screen distance from the top edge of WINDOW, such as `8` or `1c`.}
            example {
                bind .gf <Motion> {set ::my %y}
                event generate .gf <Motion> -y 8
                set my
            } 8
            error {event generate .gf <1> -y a} {bad screen distance "a"} NONE -tcl 8.6
            error {event generate .gf <1> -y a} {expected screen distance but got "a"} {TK VALUE PIXELS} -tcl 9.1
        }
    }
}
