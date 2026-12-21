# The widget reference: ttk::checkbutton. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command ttk::checkbutton {
    area ttk
    kind widget
    since 1.0.0-beta.1
    synopsis {ttk::checkbutton PATHNAME ?OPTION VALUE ...?}
    summary {Makes a themed check button: a box with a text that the user turns on and off.}
    description {
        Makes a themed check button with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. A click sets the variable of `-variable` to `-onvalue` or to `-offvalue`, and then runs `-command`.

        The button follows its variable: it has the state flag `selected` while the variable has the value of `-onvalue`. While the variable does not exist, it has the flag `alternate`, for a third state.

        The parent of PATHNAME must exist, and PATHNAME must not. The class of the button is `TCheckbutton`, the name of its style. In ztk the button uses the code and the CSS rules of the classic `checkbutton`. The style `Switch.TCheckbutton` of ztk draws the button as a switch.
    }
    returns {PATHNAME.}
    difference {`-cursor` accepts each value with no check. Tk 8.6.16 gives an error for a cursor name that does not exist.}
    difference {The errors of `state`, `instate`, `identify`, and of an unknown widget command have the error code `NONE`. Tk 8.6.16 gives a code such as `TTK VALUE STATE` or `TCL LOOKUP INDEX`. The error of `-underline` has the code `TCL VALUE NUMBER`, where Tk 8.6.16 gives `TCL VALUE INTEGER`.}
    difference {The states `active` and `hover` are one flag, so `state active` turns on both.}
    difference {The error of a wrong count of arguments of `invoke` has the error code `NONE`. Tk 8.6.16 gives `TCL WRONGARGS`.}
    see {ttk::button ttk::label {ttk::checkbutton invoke}}
    difference {A press of button 1 changes the value. In Tk 8.6.16 the release changes it, and a release away from the button changes no value.}
    binding <Enter> {The pointer is over the button: the theme draws the hover look (the state `active`).}
    binding <Leave> {The pointer leaves the button, and the hover look goes.}
    binding <Button-1> {A press switches the variable between `-onvalue` and `-offvalue` and runs the `-command` script at once, as `invoke` does. A press on a disabled button changes no value.}
    binding <Key-space> {Switches the variable and runs the `-command` script, as `invoke` does.}
    binding <Key-Return> {The same as the space key.}
    event <<Invoke>> {The same as the space key. `event generate .c <<Invoke>>` sends it.}
    state selected {The variable holds the `-onvalue`: the theme draws a check mark.}
    state alternate {The variable does not exist, or holds an empty string: the theme draws a dash, the mixed state.}
    state active {The pointer is over the button. `hover` is the same flag in ztk.}
    state pressed {Button 1 is down on the button.}
    state focus {The button has the keyboard focus.}
    state disabled {The button changes no value, and the theme draws it grayed.}
    look {{} selected alternate active focus disabled {selected disabled}} -with {-text Agree -variable ::ref::off} -note {`::ref::off` holds 0, the `-offvalue`, so the button with no flag is clear.}
    example {
        ttk::checkbutton .wifi -text "Wi-Fi" -variable wifi
        .wifi invoke
        set wifi
    } 1
    example {winfo class [ttk::checkbutton .bt -text Bluetooth]} TCheckbutton
    error {ttk::checkbutton .x -foo b} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        ttk::checkbutton .twice
        ttk::checkbutton .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {ttk::checkbutton .no.c} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {ttk::checkbutton} {wrong # args: should be "ttk::checkbutton pathName ?-option value ...?"} {TCL WRONGARGS}
    option -class {
        value CLASS
        type {class name}
        default {}
        summary {The class of the widget for the option database and for the bindings, set only at creation.}
        description {
            The class name replaces the class of the style, such as `TCheckbutton`, in `winfo class` and in the bind tags of the widget. Give it in the call that makes the widget. A later `configure` of the option gives an error.
        }
        example {
            ttk::checkbutton .tccl -class Fancy
            winfo class .tccl
        } Fancy
        example {
            ttk::checkbutton .tccl3
            winfo class .tccl3
        } TCheckbutton
        error {
            ttk::checkbutton .tccl2
            .tccl2 configure -class Other
        } {attempt to change read-only option} NONE
    }
    option -command {
        value SCRIPT
        type script
        default {}
        dbname command
        dbclass Command
        summary {The script that runs after a click or `invoke` changes the variable.}
        description {
            The script runs at the global level after the button sets its variable. Its result is the result of `invoke`, and an error of the script is the error of `invoke`. The variable keeps its new value after an error.
        }
        example {
            ttk::checkbutton .tccm -variable tccm -command {lappend ::tclog $::tccm}
            .tccm invoke
            .tccm invoke
            set ::tclog
        } {1 0}
        error {
            ttk::checkbutton .tccm2 -variable tccm2 -command {error boom}
            .tccm2 invoke
        } boom NONE
    }
    option -compound {
        value PLACE
        type compound
        default {}
        dbname compound
        dbclass Compound
        summary {Which of the text and the image show, and the place of the image.}
        description {
            An empty value or `none` shows the image when there is one, else the text. `text` shows only the text, and `image` shows only the image. `center`, `top`, `bottom`, `left`, and `right` show the two together, with the image at that side of the text, or under it with `center`.
        }
        values {none text image center top bottom left right}
        example {
            image create photo tcpic -width 40 -height 20
            ttk::checkbutton .tccpi -image tcpic -text Save
            ttk::checkbutton .tccpl -image tcpic -text Save -compound left
            expr {[winfo reqwidth .tccpl] > [winfo reqwidth .tccpi]}
        } 1
        error {ttk::checkbutton .tcco -compound sideways} {bad compound "sideways": must be none, text, image, center, top, bottom, left, or right} {TCL LOOKUP INDEX compound sideways} -tcl 8.6
        error {ttk::checkbutton .tcco -compound sideways} {bad compound "sideways": must be none, text, image, center, top, bottom, left, right, or ""} {TCL LOOKUP INDEX compound sideways} -tcl 9.1
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default {}
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the widget.}
        description {
            A cursor name of Tk, such as `hand2` or `xterm`. An empty value uses the cursor of the parent.
        }
        noerrors {ztk stores each value of the option with no check.}
        example {
            ttk::checkbutton .tccu -cursor hand2
            .tccu cget -cursor
        } hand2
    }
    option -image {
        value IMAGESPEC
        type {image list}
        default {}
        dbname image
        dbclass Image
        summary {An image to show, with other images for some states.}
        description {
            The first word is the name of an image of `image create`. More words are pairs of a state spec and an image, such as `{pic disabled pic2}`. With an image and `-compound none`, the widget shows the image and no text. The image must exist when the option is set.
        }
        example {
            image create photo tcicon -width 40 -height 20
            ttk::checkbutton .tcim -image tcicon
            expr {[winfo reqheight .tcim] >= 20}
        } 1
        error {ttk::checkbutton .tcim3 -image noimage} {image "noimage" doesn't exist} {TK LOOKUP IMAGE noimage} -tcl 8.6
        error {ttk::checkbutton .tcim3 -image noimage} {image "noimage" does not exist} {TK LOOKUP IMAGE noimage} -tcl 9.1
    }
    option -justify {
        value JUSTIFY
        type justify
        default {}
        dbname justify
        dbclass Justify
        tcl 9.1
        summary {How the lines of a text of several lines line up, in Tcl 9.1 mode.}
        description {
            `left`, `center`, or `right` lines up each line of the text in the space of the longest line. The empty value, the default, takes the place of the style. Tk 9 has this option, so it exists only in Tcl 9.1 mode.
        }
        values {left center right}
        example {
            ttk::button .tbju -text "One\nTwo lines" -justify right
            .tbju cget -justify
        } right
        error {ttk::button .tbju2 -justify middle} {bad justification "middle": must be left, right, center, or ""} {TCL LOOKUP INDEX justification middle} -tcl 9.1
    }

    option -offvalue {
        value VALUE
        type string
        default 0
        dbname offValue
        dbclass OffValue
        summary {The value of the variable while the button is off.}
        description {A click on a button that is on sets the variable to this value.}
        noerrors {Each string is a valid value.}
        example {
            ttk::checkbutton .tcof -variable tcof -onvalue yes -offvalue no
            .tcof invoke
            .tcof invoke
            set tcof
        } no
    }
    option -onvalue {
        value VALUE
        type string
        default 1
        dbname onValue
        dbclass OnValue
        summary {The value of the variable while the button is on.}
        description {A click on a button that is off sets the variable to this value. The button has the flag `selected` while the variable has this value.}
        noerrors {Each string is a valid value.}
        example {
            ttk::checkbutton .tcon -variable tcon -onvalue yes -offvalue no
            set tcon yes
            .tcon instate selected
        } 1
    }
    option -padding {
        look {{} 4 {16 4}} -with {-text Agree -variable ::ref::off}
        value PADDING
        type {list of distances}
        default {}
        dbname padding
        dbclass Pad
        summary {The space between the border and the content, in place of the padding of the style.}
        description {
            A list of 1 to 4 distances: left, top, right, and bottom. One value is the space at each side. Two values are the left and right space and the top and bottom space. A missing third value is the first, and a missing fourth value is the second. An empty value uses the padding of the style.
        }
        noerrors {ztk stores each value at `configure`, as Tk 8.6.16 does.}
        example {
            ttk::checkbutton .tcpa -text Hi
            ttk::checkbutton .tcpa30 -text Hi -padding 30
            expr {[winfo reqwidth .tcpa30] > [winfo reqwidth .tcpa]}
        } 1
    }
    option -state {
        look {normal disabled} -with {-text Agree -variable ::ref::off}
        value STATE
        type string
        default normal
        dbname state
        dbclass State
        summary {A state for compatibility with the classic widgets: `normal` or `disabled`.}
        description {
            `disabled` sets the state flag `disabled` of the widget, and `normal` clears it. The `state` command changes the flags with no change of this option. ztk stores each other value with no check.
        }
        noerrors {ztk stores each value of the option with no check, as Tk 8.6.16 does.}
        example {
            ttk::checkbutton .tcst -state disabled
            .tcst instate disabled
        } 1
        example {
            ttk::checkbutton .tcst2
            .tcst2 state disabled
            .tcst2 cget -state
        } normal -note {The `state` command does not change the option.}
    }
    option -style {
        look {TCheckbutton Switch.TCheckbutton} -with {-text Agree -variable ::ref::off}
        value STYLE
        type {style name}
        default {}
        dbname style
        dbclass Style
        summary {The style of the widget, such as `TCheckbutton` or a style of the script such as `Accent.TCheckbutton`.}
        description {
            An empty value uses the style `TCheckbutton`. A style name of the script ends with the name of the base style, such as `Accent.TCheckbutton`, and `ttk::style configure` and `ttk::style map` give it its options. A style with no settings looks like its base style.
        }
        noerrors {ztk stores each value of the option with no check, as Tk 8.6.16 does at creation.}
        example {
            ttk::style configure Accent.TCheckbutton -foreground white
            ttk::checkbutton .tcsy -style Accent.TCheckbutton
            .tcsy cget -style
        } Accent.TCheckbutton
    }
    option -takefocus {
        value VALUE
        type {boolean, empty, or script}
        default ttk::takefocus
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the widget.}
        description {
            `1` puts the widget in the order of the Tab key, and `0` leaves it out. An empty value uses the default rule of Tk. A script, such as the default `ttk::takefocus`, runs with the path of the widget appended, and its result is the answer. `ttk::takefocus` gives 1 when the widget is not disabled and is viewable.
        }
        noerrors {ztk stores each value of the option with no check.}
        example {
            ttk::checkbutton .tctf -takefocus 0
            .tctf cget -takefocus
        } 0
    }
    option -text {
        look {Agree {Send me the news}} -with {-variable ::ref::off}
        value TEXT
        type string
        default {}
        dbname text
        dbclass Text
        summary {The text of the widget.}
        description {
            The text that the widget shows. A newline starts a new line. A longer text makes a wider widget, unless `-width` sets the width. With `-textvariable`, the variable sets the text.
        }
        noerrors {Each string is a valid text.}
        example {
            ttk::checkbutton .tctx -text Save
            set w [winfo reqwidth .tctx]
            .tctx configure -text "Save as"
            expr {[winfo reqwidth .tctx] > $w}
        } 1
    }
    option -textvariable {
        value VAR
        type {variable name}
        default {}
        dbname textVariable
        dbclass Variable
        summary {A global variable whose value is the text of the widget.}
        description {
            The widget shows the value of the global variable VAR in place of `-text`, and changes its text when the variable changes. The variable stays after the widget is destroyed.
        }
        noerrors {Each name is a valid variable name.}
        example {
            set tctitle Open
            ttk::checkbutton .tctv -textvariable tctitle
            set w [winfo reqwidth .tctv]
            set tctitle "Open a file"
            expr {[winfo reqwidth .tctv] > $w}
        } 1
    }
    option -underline {
        value INDEX
        type integer
        default -1
        dbname underline
        dbclass Underline
        summary {The index of a character of the text to underline, for a keyboard shortcut.}
        description {
            The index from 0 of the character of `-text` to underline. -1 underlines no character. The underline is a hint for a shortcut key, and the script binds the key itself.
        }
        example {
            ttk::checkbutton .tcun -text Save -underline 0
            .tcun cget -underline
        } 0
        error {ttk::checkbutton .tcun2 -underline x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {ttk::checkbutton .tcun2 -underline x} {bad index "x": must be integer?[+-]integer?, end?[+-]integer?, or ""} NONE -tcl 9.1
    }
    option -variable {
        value VAR
        type {variable name}
        default {}
        dbname variable
        dbclass Variable
        summary {The global variable that holds the value of the button.}
        description {
            The button sets the variable to `-onvalue` or `-offvalue`, and shows the value that the variable has. The default is a variable with the name of the path of the widget, such as `::.wifi`. The button does not set the variable before the first click.
        }
        noerrors {Each name is a valid variable name.}
        example {
            ttk::checkbutton .tcva
            list [.tcva cget -variable] [info exists ::.tcva]
        } {.tcva 0}
        example {
            ttk::checkbutton .tcva2 -variable tcva2
            set tcva2 1
            .tcva2 state
        } selected
    }
    option -width {
        value CHARS
        type integer
        default {}
        dbname width
        dbclass Width
        summary {The width of the text area in average characters of the font.}
        description {
            A positive value sets the width of the text area. A negative value sets a minimum width, and a longer text makes the widget wider. An empty value makes the widget as wide as its content.
        }
        noerrors {ztk stores each value at `configure`, as Tk 8.6.16 does.}
        example {
            ttk::checkbutton .tcwi -text Hi
            ttk::checkbutton .tcwi10 -text Hi -width 10
            expr {[winfo reqwidth .tcwi10] > [winfo reqwidth .tcwi]}
        } 1
    }

    subcommand invoke {
        synopsis {PATHNAME invoke}
        summary {Turns the button over, as a click does, and runs its command.}
        description {
            Sets the variable to `-offvalue` when it has the value of `-onvalue`, else to `-onvalue`. Then runs `-command` at the global level and gives its result. A button with the state flag `disabled` makes no change, runs no script, and gives an empty string.
        }
        returns {The result of the `-command` script, or an empty string.}
        see {{ttk::checkbutton configure}}
        example {
            ttk::checkbutton .tciv -variable tciv
            .tciv invoke
            list $tciv [.tciv state]
        } {1 selected}
        example {
            ttk::checkbutton .tciv2 -variable tciv2 -state disabled
            .tciv2 invoke
            info exists tciv2
        } 0
        error {ttk::checkbutton .tciv3; .tciv3 invoke x} {wrong # args: should be ".tciv3 invoke"} {TCL WRONGARGS}
    }
    subcommand state {
        synopsis {PATHNAME state ?STATESPEC?}
        summary {Gives the state flags of the widget, or turns flags on and off.}
        description {
            With no argument, gives the list of the flags that are on. The flags are `active`, `disabled`, `focus`, `pressed`, `selected`, `background`, `alternate`, `invalid`, `readonly`, `hover`, and the user flags `user1` to `user6`.

            STATESPEC is a list of flags. A flag turns on, and a flag with a `!` before it turns off. The result is a spec that undoes the change: the flags that changed, each with the opposite form. A script can give that result to `state` to restore the old flags.
        }
        returns {The flags that are on, or a spec that undoes the change.}
        see {{ttk::checkbutton instate}}
        example {
            ttk::checkbutton .tcsx
            .tcsx state {disabled}
        } !disabled
        example {
            ttk::checkbutton .tcsx2
            .tcsx2 state {disabled invalid}
            .tcsx2 instate {disabled invalid}
        } 1
        example {
            ttk::checkbutton .tcsx3
            set undo [.tcsx3 state readonly]
            .tcsx3 state $undo
            .tcsx3 instate readonly
        } 0
        error {ttk::checkbutton .tcsx4; .tcsx4 state bogus} {Invalid state name bogus} {TTK VALUE STATE}
        error {ttk::checkbutton .tcsx5; .tcsx5 state a b} {wrong # args: should be ".tcsx5 state state-spec"} {TCL WRONGARGS}
    }
    subcommand instate {
        synopsis {PATHNAME instate STATESPEC ?SCRIPT?}
        summary {Tests the state flags of the widget, and runs a script when they match.}
        description {
            STATESPEC is a list of flags, each with an optional `!` before it. The spec matches when each plain flag is on and each flag with `!` is off. With no SCRIPT, gives 1 for a match and 0 for no match. With SCRIPT, runs it at the global level on a match and gives its result, else gives an empty string.
        }
        returns {1 or 0, or the result of SCRIPT.}
        see {{ttk::checkbutton state}}
        example {
            ttk::checkbutton .tcis
            .tcis state disabled
            list [.tcis instate disabled] [.tcis instate !disabled]
        } {1 0}
        example {
            ttk::checkbutton .tcis2
            .tcis2 instate !disabled {list ok}
        } ok
        error {ttk::checkbutton .tcis3; .tcis3 instate} {wrong # args: should be ".tcis3 instate state-spec ?script?"} {TCL WRONGARGS}
        error {ttk::checkbutton .tcis4; .tcis4 instate bogus} {Invalid state name bogus} {TTK VALUE STATE}
    }
    subcommand identify {
        synopsis {PATHNAME identify ?element? X Y}
        summary {Gives the name of the element of the widget at a point.}
        description {
            X and Y are pixels from the top left corner of the widget. The result is the name of the element at that point, such as `label`. A point outside the widget, or a widget that is not on the screen, gives an empty string. The word `element` before X and Y gives the same result.
        }
        returns {The name of an element, or an empty string.}
        see {{ttk::checkbutton state}}
        example {
            ttk::checkbutton .tcid
            .tcid identify 5 5
        } {} -note {The widget is not on the screen yet.}
        error {ttk::checkbutton .tcid2; .tcid2 identify foo 1 1} {bad option "foo": must be element} NONE
        error {ttk::checkbutton .tcid3; .tcid3 identify 1} {wrong # args: should be ".tcid3 identify ?what? x y"} {TCL WRONGARGS}
    }
    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the widget.}
        description {
            Gives the value of OPTION. With no value from the script, the value is the default of the option. The option needs its full name.
        }
        returns {The value of the option.}
        see {{ttk::checkbutton configure}}
        example {
            ttk::checkbutton .tccg -cursor hand2
            .tccg cget -cursor
        } hand2
        error {ttk::checkbutton .tccg3; .tccg3 cget -bogus} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
        error {ttk::checkbutton .tccg4; .tccg4 cget} {wrong # args: should be ".tccg4 cget option"} {TCL WRONGARGS}
    }
    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the widget.}
        description {
            With no argument, gives a list with an entry for each option. With one OPTION, gives its entry: the option, its database name, its database class, the default, and the value.

            With pairs of options and values, sets each option in order and gives an empty string. A bad value stops at that option with an error.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{ttk::checkbutton cget}}
        example {
            ttk::checkbutton .tccf -cursor hand2
            .tccf configure -cursor
        } {-cursor cursor Cursor {} hand2}
        example {
            ttk::checkbutton .tccf3
            llength [.tccf3 configure]
        } 16 -tcl 8.6
        example {
            ttk::checkbutton .tccf3
            llength [.tccf3 configure]
        } 17 -tcl 9.1
        error {ttk::checkbutton .tccf4; .tccf4 configure -cursor hand2 -style} {value for "-style" missing} {TK VALUE_MISSING}
        error {ttk::checkbutton .tccf5; .tccf5 configure -bogus 1} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
    }
}
