# The widget reference: scale. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command scale {
    area widgets
    kind widget
    since 1.0.0-beta.1
    synopsis {scale PATHNAME ?OPTION VALUE ...?}
    summary {Makes a scale: a slider that selects a number in a range.}
    description {
        Makes a scale widget with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. The user drags the slider along a trough, or clicks the trough, to change the value. The value goes from `-from` to `-to` in steps of `-resolution`. `-variable` links a global variable to the value, and `-command` runs at each change of the user.

        The parent of PATHNAME must exist, and PATHNAME must not. A scale is a `Scale` in CSS and for the option database, and `ztk::class` gives it a style class for a stylesheet. The default `-orient` is `vertical`.
    }
    returns {PATHNAME.}
    difference {A press on the trough moves one step. Holding the button does not repeat, so `-repeatdelay` and `-repeatinterval` have no effect.}
    difference {An error of a wrong count of arguments of a widget command, or of a bad number in `set`, has the `-errorcode` `NONE`. Tk 8.6.16 gives `TCL WRONGARGS` or `TCL VALUE NUMBER`.}
    difference {In the look of ztk, `-foreground`, `-relief`, `-sliderlength`, `-sliderrelief`, `-troughcolor`, `-width`, `-highlightbackground`, and `-highlightcolor` change no pixel: the theme draws the trough, the slider, and the value. The classic look (`ztk --theme classic`) draws them as Tk 8.6.16. A scale with `-state disabled` is faded in each look.}
    see {scrollbar entry {scale set} {scale configure}}
    binding <Button-1> {A press on the slider starts a drag, and gives the widget the focus. A press on the trough moves the value one step of `-resolution` toward the pointer.}
    binding <B1-Motion> {During a drag, the slider follows the pointer, and the value changes.}
    binding <ButtonRelease-1> {Ends the drag.}
    binding <Control-Button-1> {A press on the trough sets the value to the end of the scale on the side of the pointer: `-from` or `-to`.}
    binding <Button-2> {Sets the value at the pointer.}
    binding <Key-Left> {Moves the value one step of `-resolution` toward `-from`. Up does the same.}
    binding <Key-Right> {Moves the value one step of `-resolution` toward `-to`. Down does the same.}
    binding <Control-Key-Left> {Moves the value one big step toward `-from`: `-bigincrement`, or a tenth of the range when it is 0. Control-Up does the same.}
    binding <Control-Key-Right> {Moves the value one big step toward `-to`. Control-Down does the same.}
    binding <Key-Home> {Sets the value to `-from`.}
    binding <Key-End> {Sets the value to `-to`.}
    example {
        scale .volume -from 0 -to 10 -orient horizontal
        .volume set 7
        .volume get
    } 7
    example {
        scale .zoom -to 200 -resolution 25 -variable zoom
        .zoom set 110
        set zoom
    } 100 -note {The scale rounds 110 to a multiple of 25.}
    example {winfo class [scale .go]} Scale
    error {scale .x -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        scale .twice
        scale .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {scale .no.b} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {scale} {wrong # args: should be "scale pathName ?-option value ...?"} {TCL WRONGARGS}
    option -activebackground {
        value COLOR
        type color
        default {#ececec}
        dbname activeBackground
        dbclass Foreground
        summary {The background color of the active state, in the look of Tk on X11.}
        description {
            The color of the slider while the pointer is over it. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            scale .activebackground -activebackground {#336699}
            .activebackground cget -activebackground
        } {#336699}
        error {scale .activebackground2 -activebackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -background {
        look {#fde68a #bfdbfe} -with {-variable ::ref::level -to 100}
        value COLOR
        type color
        default {#d9d9d9}
        dbname background
        dbclass Background
        summary {The background color of the scale.}
        description {
            The color behind the content. `-bg` is the same option. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            scale .background -background {#336699}
            .background cget -background
        } {#336699}
        error {scale .background2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -bigincrement {
        value NUMBER
        type number
        default 0
        dbname bigIncrement
        dbclass BigIncrement
        summary {The size of a large step of the keyboard.}
        description {
            Control with an arrow key moves the value by this step. 0 makes the step a tenth of the range.
        }
        example {
            scale .bigincrement -bigincrement 2.5
            .bigincrement cget -bigincrement
        } 2.5
        error {scale .bigincrement2 -bigincrement x} {expected floating-point number but got "x"} {TCL VALUE NUMBER}
    }
    option -borderwidth {
        look {0 1 4} -with {-variable ::ref::level -to 100 -relief solid}
        value DISTANCE
        type {screen distance}
        default 0
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border of the scale.}
        description {
            The width of the border around the scale. `-bd` is the same option. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            scale .borderwidth -borderwidth 4
            .borderwidth cget -borderwidth
        } 4
        error {scale .borderwidth2 -borderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {scale .borderwidth2 -borderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -command {
        value PREFIX
        type script
        default {}
        dbname command
        dbclass Command
        summary {A command prefix that the scale calls when the user changes the value.}
        description {
            The scale adds the new value as one more word and runs the command at the global level, at once after a change of the user. After `set` with a `-command`, the scale runs it at idle with its value then, once for the calls of `set` before it, as in Tk. A change of the variable runs no command.
        }
        example {
            scale .command -command {set ::done 1}
            .command cget -command
        } {set ::done 1}
        noerrors {ztk stores each prefix with no check.}
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default {}
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the scale.}
        description {
            A cursor name of Tk, such as `hand2` or `xterm`. A value that starts with `@` names a file. An empty value uses the cursor of the parent.
        }
        example {
            scale .cursor -cursor hand2
            .cursor cget -cursor
        } hand2
        error {scale .cursor2 -cursor nocursor} {bad cursor spec "nocursor"} {TK VALUE CURSOR}
    }
    option -digits {
        value N
        type integer
        default 0
        dbname digits
        dbclass Digits
        summary {The count of significant digits of the value.}
        description {
            The scale rounds its value to this count of digits for `get`, the variable, and the text of the value. 0 or less, or more than 17, uses the fewest digits that show each step of `-resolution`. When both ends are under 1 and the form with an exponent is shorter, the value has that form, such as `6e-05`, as in Tk.
        }
        example {
            scale .digits -digits 5
            .digits cget -digits
        } 5
        error {scale .digits2 -digits x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {scale .digits2 -digits x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -font {
        look {TkDefaultFont {Helvetica 16 bold}} -with {-variable ::ref::level -to 100}
        value FONT
        type font
        default TkDefaultFont
        dbname font
        dbclass Font
        summary {The font of the label, the value, and the tick marks.}
        description {
            A font name, such as `TkDefaultFont`, or a font description, such as `{Helvetica 12 bold}`. A family that does not exist falls back to a font of the system.
        }
        example {
            scale .font -font {Helvetica 12 bold}
            .font cget -font
        } {Helvetica 12 bold}
        error {scale .font2 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE INTEGER} -tcl 8.6
        error {scale .font2 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -foreground {
        value COLOR
        type color
        default {#000000}
        dbname foreground
        dbclass Foreground
        summary {The color of the label, the value, and the tick marks.}
        description {
            `-fg` is the same option. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            scale .foreground -foreground {#336699}
            .foreground cget -foreground
        } {#336699}
        error {scale .foreground2 -foreground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -from {
        value NUMBER
        type number
        default 0
        dbname from
        dbclass From
        summary {The value at the left or top end of the scale.}
        description {
            The value of the slider at the start of the scale. `-from` can be larger than `-to`, and the scale then counts down.
        }
        example {
            scale .from -from 10 -to 0
            .from set 3
            .from get
        } 3
        error {scale .from2 -from x} {expected floating-point number but got "x"} {TCL VALUE NUMBER}
    }
    option -highlightbackground {
        value COLOR
        type color
        default {#d9d9d9}
        dbname highlightBackground
        dbclass HighlightBackground
        summary {The color of the focus ring while the scale has no focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the scale does not have the focus. ztk stores the value with no effect.
        }
        example {
            scale .highlightbackground -highlightbackground {#336699}
            .highlightbackground cget -highlightbackground
        } {#336699}
        error {scale .highlightbackground2 -highlightbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightcolor {
        value COLOR
        type color
        default {#000000}
        dbname highlightColor
        dbclass HighlightColor
        summary {The color of the focus ring while the scale has the focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the scale has the focus. ztk stores the value with no effect.
        }
        example {
            scale .highlightcolor -highlightcolor {#336699}
            .highlightcolor cget -highlightcolor
        } {#336699}
        error {scale .highlightcolor2 -highlightcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightthickness {
        value DISTANCE
        type {screen distance}
        default 1
        dbname highlightThickness
        dbclass HighlightThickness
        summary {The width of the focus ring, in the look of Tk on X11.}
        description {
            The width of the ring around the scale that shows the focus. The modern theme draws the focus with the stylesheet.
        }
        example {
            scale .highlightthickness -highlightthickness 4
            .highlightthickness cget -highlightthickness
        } 4
        error {scale .highlightthickness2 -highlightthickness x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {scale .highlightthickness2 -highlightthickness x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -label {
        look {{} Volume} -with {-variable ::ref::level -to 100 -orient horizontal}
        value TEXT
        type string
        default {}
        dbname label
        dbclass Label
        summary {A text that the scale shows next to the slider.}
        description {
            The scale shows the label at its top left side. An empty value shows no label.
        }
        example {
            scale .label -label Size
            .label cget -label
        } Size
        noerrors {Each string is a valid label.}
    }
    option -length {
        look {60 100 200} -with {-variable ::ref::level -to 100 -orient horizontal}
        value DISTANCE
        type {screen distance}
        default 100
        dbname length
        dbclass Length
        summary {The length of the long side of the scale.}
        description {
            The scale asks for this length along its `-orient` direction. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            scale .length -length 4
            .length cget -length
        } 4
        error {scale .length2 -length x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {scale .length2 -length x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -orient {
        look {vertical horizontal} -with {-variable ::ref::level -to 100}
        value WORD
        type orient
        default vertical
        dbname orient
        dbclass Orient
        summary {The direction of the scale: horizontal or vertical.}
        description {
            The scale lies along this direction.
        }
        values {horizontal vertical}
        example {
            scale .orient -orient horizontal
            .orient cget -orient
        } horizontal
        error {scale .orient2 -orient bogus} {bad orient "bogus": must be horizontal or vertical} {TCL LOOKUP INDEX orient bogus}
    }
    option -relief {
        value RELIEF
        type relief
        default flat
        dbname relief
        dbclass Relief
        summary {The 3-D look of the border.}
        description {
            The style of the border: `raised` and `sunken` look 3-D, and `groove` and `ridge` are lines. The theme draws the border, and the CSS of the theme can give a relief its own look with `border-style`.
        }
        values {flat groove raised ridge solid sunken}
        example {
            scale .relief -relief groove
            .relief cget -relief
        } groove
        error {scale .relief2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -repeatdelay {
        value N
        type integer
        default 300
        dbname repeatDelay
        dbclass RepeatDelay
        summary {The time in milliseconds before a held button starts to repeat.}
        description {
            In Tk, a press that is held on the trough repeats its step after this delay. ztk stores the value with no effect: a press moves one step.
        }
        example {
            scale .repeatdelay -repeatdelay 5
            .repeatdelay cget -repeatdelay
        } 5
        error {scale .repeatdelay2 -repeatdelay x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {scale .repeatdelay2 -repeatdelay x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -repeatinterval {
        value N
        type integer
        default 100
        dbname repeatInterval
        dbclass RepeatInterval
        summary {The time in milliseconds between two repeats of a held button.}
        description {
            In Tk, a held press repeats its step at this interval. ztk stores the value with no effect.
        }
        example {
            scale .repeatinterval -repeatinterval 5
            .repeatinterval cget -repeatinterval
        } 5
        error {scale .repeatinterval2 -repeatinterval x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {scale .repeatinterval2 -repeatinterval x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -resolution {
        value NUMBER
        type number
        default 1
        dbname resolution
        dbclass Resolution
        summary {The step of the value.}
        description {
            The scale rounds each value to a multiple of this step. 0 or less turns off the rounding.
        }
        example {
            scale .resolution -to 100 -resolution 5
            .resolution set 42
            .resolution get
        } 40
        error {scale .resolution2 -resolution x} {expected floating-point number but got "x"} {TCL VALUE NUMBER}
    }
    option -showvalue {
        look {1 0} -with {-variable ::ref::level -to 100 -orient horizontal}
        value BOOLEAN
        type boolean
        default 1
        dbname showValue
        dbclass ShowValue
        summary {Whether the scale shows its value next to the slider.}
        description {
            With a true value, the scale shows the current value as text.
        }
        example {
            scale .showvalue -showvalue 0
            .showvalue cget -showvalue
        } 0
        error {scale .showvalue2 -showvalue maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -sliderlength {
        value DISTANCE
        type {screen distance}
        default 30
        dbname sliderLength
        dbclass SliderLength
        summary {The length of the slider along the scale.}
        description {
            In Tk, the slider has this size along the trough. ztk stores the value with no effect: the theme gives the size of the slider.
        }
        example {
            scale .sliderlength -sliderlength 4
            .sliderlength cget -sliderlength
        } 4
        error {scale .sliderlength2 -sliderlength x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {scale .sliderlength2 -sliderlength x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -sliderrelief {
        value RELIEF
        type relief
        default raised
        dbname sliderRelief
        dbclass SliderRelief
        summary {The relief of the slider.}
        description {
            In Tk, the slider has this 3-D look. ztk stores the value with no effect.
        }
        values {flat groove raised ridge solid sunken}
        example {
            scale .sliderrelief -sliderrelief groove
            .sliderrelief cget -sliderrelief
        } groove
        error {scale .sliderrelief2 -sliderrelief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -state {
        value STATE
        type state
        default normal
        dbname state
        dbclass State
        summary {The state of the scale: normal, active, or disabled.}
        description {
            `disabled` blocks the changes of the user and of `set`. `active` shows the slider with `-activebackground`.
        }
        values {active disabled normal}
        example {
            scale .state -state disabled
            .state set 5
            .state get
        } 0 -note {A disabled scale keeps its value.}
        error {scale .state2 -state busy} {bad state "busy": must be active, disabled, or normal} {TCL LOOKUP INDEX state busy}
    }
    option -takefocus {
        value TEXT
        type string
        default {}
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the scale.}
        description {
            `1` puts the scale in the order of the Tab key, and `0` leaves it out. An empty value uses the default rule of Tk for the widget. In Tk the value can also be a script, and its result is the answer. ztk stores each value with no check.
        }
        example {
            scale .takefocus -takefocus 1
            .takefocus cget -takefocus
        } 1
        noerrors {ztk stores each value of the option with no check.}
    }
    option -tickinterval {
        look {0 25 50} -with {-variable ::ref::level -to 100 -orient horizontal -length 200}
        value NUMBER
        type number
        default 0
        dbname tickInterval
        dbclass TickInterval
        summary {The distance between two tick values.}
        description {
            The scale shows the values at each multiple of this distance along the trough. 0 shows no tick values.
        }
        example {
            scale .tickinterval -tickinterval 2.5
            .tickinterval cget -tickinterval
        } 3.0 -note {The scale rounds the value to a whole count of steps of `-resolution`, as Tk 8.6.16 does.}
        error {scale .tickinterval2 -tickinterval x} {expected floating-point number but got "x"} {TCL VALUE NUMBER}
    }
    option -to {
        value NUMBER
        type number
        default 100
        dbname to
        dbclass To
        summary {The value at the right or bottom end of the scale.}
        description {
            The value of the slider at the end of the scale. `set` limits a value to the range between `-from` and `-to`.
        }
        example {
            scale .to -to 50
            .to set 80
            .to get
        } 50
        error {scale .to2 -to x} {expected floating-point number but got "x"} {TCL VALUE NUMBER}
    }
    option -troughcolor {
        value COLOR
        type color
        default {#b3b3b3}
        dbname troughColor
        dbclass Background
        summary {The color of the trough, in the look of Tk on X11.}
        description {
            The color of the long area that the slider moves in. ztk stores the value with no effect.
        }
        example {
            scale .troughcolor -troughcolor {#336699}
            .troughcolor cget -troughcolor
        } {#336699}
        error {scale .troughcolor2 -troughcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -variable {
        value VAR
        type {variable name}
        default {}
        dbname variable
        dbclass Variable
        summary {A global variable that holds the value of the scale.}
        description {
            The scale sets the variable when its value changes, and a change of the variable moves the slider. When the variable has no value, the scale sets it to its value, also after an `unset` of the variable.
        }
        example {
            scale .variable -variable level
            .variable set 20
            set level
        } 20
        example {
            set volume 30
            scale .variable2 -variable volume
            .variable2 get
        } 30
        noerrors {Each name is a valid variable name.}
    }
    option -width {
        value DISTANCE
        type {screen distance}
        default 15
        dbname width
        dbclass Width
        summary {The width of the short side of the scale.}
        description {
            The size of the trough across the `-orient` direction. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            scale .width -width 4
            .width cget -width
        } 4
        error {scale .width2 -width x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {scale .width2 -width x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }

    subcommand coords {
        synopsis {PATHNAME coords ?VALUE?}
        summary {Gives the point in the scale of a value.}
        description {
            Gives the x and the y in pixels, from the corner of the scale, of the center of the trough at VALUE. With no VALUE, uses the current value. The point depends on the size of the scale, so use it after `update`.
        }
        returns {A list of two integers.}
        see {{scale get} {scale identify}}
        example {
            scale .co -orient horizontal
            pack .co
            update
            llength [.co coords 50]
        } 2
        error {scale .co2; .co2 coords 1 2} {wrong # args: should be ".co2 coords ?value?"} {TCL WRONGARGS}
    }

    subcommand get {
        synopsis {PATHNAME get ?X Y?}
        summary {Gives the value of the scale, or the value at a point.}
        description {
            With no argument, gives the current value, rounded by `-resolution` and `-digits`. With X and Y, gives the value at that point of the trough, in pixels from the corner of the scale.
        }
        returns {A number.}
        see {{scale set} {scale coords}}
        example {
            scale .ge -to 100
            .ge set 30
            .ge get
        } 30
        example {
            scale .ge2 -orient horizontal
            pack .ge2
            update
            .ge2 get {*}[.ge2 coords 40]
        } 40
        error {scale .ge3; .ge3 get x} {wrong # args: should be ".ge3 get ?x y?"} {TCL WRONGARGS}
    }

    subcommand identify {
        synopsis {PATHNAME identify X Y}
        summary {Gives the part of the scale at a point.}
        description {
            Gives `slider`, `trough1` for the trough before the slider, `trough2` for the trough after the slider, or an empty string for a point on no part. X and Y are in pixels from the corner of the scale.
        }
        returns {`slider`, `trough1`, `trough2`, or an empty string.}
        see {{scale coords}}
        example {
            scale .id -orient horizontal
            pack .id
            update
            .id identify {*}[.id coords]
        } slider
        error {scale .id2; .id2 identify 1} {wrong # args: should be ".id2 identify x y"} {TCL WRONGARGS}
    }

    subcommand set {
        synopsis {PATHNAME set VALUE}
        summary {Sets the value of the scale.}
        description {
            Moves the slider to VALUE. The scale limits the value to the range of `-from` and `-to`, rounds it by `-resolution`, and sets the variable of `-variable`. It runs `-command` at idle (see `-command`). A scale with `-state disabled` keeps its value.
        }
        returns {An empty string.}
        see {{scale get}}
        example {
            scale .se -to 100
            .se set 400
            .se get
        } 100
        error {scale .se2; .se2 set} {wrong # args: should be ".se2 set value"} {TCL WRONGARGS}
        error {scale .se3; .se3 set high} {expected floating-point number but got "high"} {TCL VALUE NUMBER}
    }

    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the scale.}
        description {
            Gives the value of OPTION, with its full name or a short form such as `-bg`.
        }
        returns {The value of the option.}
        see {{scale configure}}
        example {
            scale .cg -orient horizontal
            .cg cget -orient
        } horizontal
        error {scale .cg2; .cg2 cget -foo} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
        error {scale .cg3; .cg3 cget} {wrong # args: should be ".cg3 cget option"} {TCL WRONGARGS}
    }

    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the scale.}
        description {
            With no argument, gives a list with an entry for each option. With one OPTION, gives its entry: the option, its database name, its database class, the default, and the value. A short form such as `-bd` has the entry `{-bd -borderwidth}`.

            With pairs of options and values, sets each option in order and gives an empty string. A bad value stops at that option with an error.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{scale cget}}
        example {
            scale .cf -orient horizontal
            .cf configure -orient
        } {-orient orient Orient vertical horizontal}
        example {
            scale .cf2
            llength [.cf2 configure]
        } 33
        error {scale .cf3; .cf3 configure -relief flat -cursor} {value for "-cursor" missing} {TK VALUE_MISSING}
        error {scale .cf4; .cf4 configure -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    }
}
