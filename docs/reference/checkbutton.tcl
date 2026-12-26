# The widget reference: checkbutton. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command checkbutton {
    area widgets
    kind widget
    since 1.0.0-beta.1
    synopsis {checkbutton PATHNAME ?OPTION VALUE ...?}
    summary {Makes a checkbutton: a button with an indicator that the user turns on and off.}
    description {
        Makes a checkbutton widget with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. A click on the checkbutton changes its state between on and off. It then sets its `-variable` to `-onvalue` or `-offvalue`, and runs its `-command`.

        The variable and the checkbutton stay equal: a script that sets the variable to `-onvalue` selects the checkbutton. A value that is neither `-onvalue` nor `-offvalue` shows the checkbutton as off, and the value of `-tristatevalue` shows the tristate.

        The parent of PATHNAME must exist, and PATHNAME must not. A checkbutton is a `Checkbutton` in CSS and for the option database, and `ztk::class` gives it a style class for a stylesheet. The style class `switch` draws the indicator as a track with a knob.

        The theme draws the border, the padding, and the indicator, so `-borderwidth`, `-padx`, and `-pady` default to 0, and a value of the script overrides the theme.
    }
    returns {PATHNAME.}
    difference {An error of a wrong count of arguments of `select`, `deselect`, `toggle`, `invoke`, or `flash` has the `-errorcode` `NONE`. Tk 8.6.16 gives `TCL WRONGARGS`.}
    difference {`-offrelief` and `-overrelief` are stored with no effect. The theme gives the look of the indicator, and a `-selectcolor` of the script fills it while the checkbutton is selected.}
    difference {`flash` gives an empty result and shows no change in ztk.}
    difference {The theme gives the border and the padding, so `-borderwidth`, `-padx`, and `-pady` default to 0. In Tk 8.6.16 the defaults are 1.}
    see {button label {checkbutton invoke} {checkbutton configure}}
    binding <Enter> {The pointer is over the button: it shows the active colors.}
    binding <Leave> {The pointer leaves the button, and the active colors go.}
    binding <Button-1> {A press switches the variable between `-onvalue` and `-offvalue` and runs the `-command` script at once, as `invoke` does. A press on a disabled button changes no value.}
    binding <Key-space> {Switches the variable and runs the `-command` script, as `invoke` does.}
    binding <Key-Return> {The same as the space key.}
    event <<Invoke>> {The same as the space key. `event generate .c <<Invoke>>` sends it.}
    difference {A press of button 1 changes the value. In Tk 8.6.16 the release changes it, and a release away from the button changes no value.}
    example {
        checkbutton .bold -text Bold
        .bold invoke
        set bold
    } 1 -note {The default variable has the name of the last part of the path.}
    example {
        checkbutton .sound -text Sound -variable sound -onvalue on -offvalue off
        set sound on
        .sound toggle
        set sound
    } off
    example {winfo class [checkbutton .go]} Checkbutton
    error {checkbutton .x -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        checkbutton .twice
        checkbutton .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {checkbutton .no.b} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {checkbutton} {wrong # args: should be "checkbutton pathName ?-option value ...?"} {TCL WRONGARGS}
    option -activebackground {
        look {#ececec #fde68a} -with {-text Agree -variable ::ref::off -state active}
        value COLOR
        type color
        default {#ececec}
        dbname activeBackground
        dbclass Foreground
        summary {The background color of the active state, in the look of Tk on X11.}
        description {
            The background of the checkbutton while the pointer is over it or its state is `active`. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            checkbutton .activebackground -activebackground {#336699}
            .activebackground cget -activebackground
        } {#336699}
        error {checkbutton .activebackground2 -activebackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -activeforeground {
        look {#888888 #b91c1c} -with {-text Agree -variable ::ref::off -state active}
        value COLOR
        type color
        default {#000000}
        dbname activeForeground
        dbclass Background
        summary {The text color of the active state, in the look of Tk on X11.}
        description {
            The color of the text while the pointer is over the checkbutton or its state is `active`.
        }
        example {
            checkbutton .activeforeground -activeforeground {#336699}
            .activeforeground cget -activeforeground
        } {#336699}
        error {checkbutton .activeforeground2 -activeforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -anchor {
        look {w center e} -with {-text Agree -variable ::ref::off -width 14}
        value ANCHOR
        type anchor
        default center
        dbname anchor
        dbclass Anchor
        summary {The place of the content in a checkbutton larger than it.}
        description {
            When the checkbutton is larger than its text or image, the anchor puts the content at that side or corner. `center` puts it in the middle.
        }
        values {n ne e se s sw w nw center}
        example {
            checkbutton .anchor -anchor w
            .anchor cget -anchor
        } w
        error {checkbutton .anchor2 -anchor middle} {bad anchor "middle": must be n, ne, e, se, s, sw, w, nw, or center} {TCL LOOKUP INDEX anchor middle}
    }
    option -background {
        look {#fde68a #bfdbfe} -with {-text Agree -variable ::ref::off}
        value COLOR
        type color
        default {#d9d9d9}
        dbname background
        dbclass Background
        summary {The background color of the checkbutton.}
        description {
            The color behind the content. `-bg` is the same option. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`. With no text color from the script, from `-foreground`, a rule, or the option database, ztk draws the text black or white when the color of the theme has less than 4.5 to 1 on this color; Tk keeps the foreground ([Differences from Tk](differences/)).
        }
        example {
            checkbutton .background -background {#336699}
            .background cget -background
        } {#336699}
        error {checkbutton .background2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -bitmap {
        value BITMAP
        type {bitmap name}
        default {}
        dbname bitmap
        dbclass Bitmap
        summary {A bitmap name of Tk to show in place of the text.}
        description {
            The name of a built-in bitmap of Tk, such as `error`, `info`, or `question`. A value that starts with `@` names a file. ztk stores the value for `cget` and shows no bitmap.
        }
        example {
            checkbutton .bitmap -bitmap error
            .bitmap cget -bitmap
        } error
        error {checkbutton .bitmap2 -bitmap nobitmap} {bitmap "nobitmap" not defined} {TK LOOKUP BITMAP nobitmap}
    }
    option -borderwidth {
        look {0 1 4} -with {-text Agree -variable ::ref::off -relief solid}
        value DISTANCE
        type {screen distance}
        default 0
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border of the checkbutton.}
        description {
            The width of the border around the checkbutton. `-bd` is the same option. The default 0 leaves the border to the theme, and a value of the script replaces it. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            checkbutton .borderwidth -borderwidth 4
            .borderwidth cget -borderwidth
        } 4
        error {checkbutton .borderwidth2 -borderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {checkbutton .borderwidth2 -borderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -command {
        value SCRIPT
        type script
        default {}
        dbname command
        dbclass Command
        summary {A script that runs when the user clicks the checkbutton.}
        description {
            The script runs at the global level after the checkbutton changes its variable. `invoke` runs it too.
        }
        example {
            checkbutton .command -command {set ::done 1}
            .command cget -command
        } {set ::done 1}
        noerrors {ztk stores each script with no check. An error of the script is the error of `invoke`.}
    }
    option -compound {
        value WORD
        type compound
        default none
        dbname compound
        dbclass Compound
        summary {Shows the image and the text together, with the image at that side.}
        description {
            With `none`, a checkbutton with an `-image` shows only the image. Each other value shows the image and the text, with the image at that side of the text, or under the text with `center`.
        }
        values {bottom center left none right top}
        example {
            checkbutton .compound -compound bottom
            .compound cget -compound
        } bottom
        error {checkbutton .compound2 -compound bogus} {bad compound "bogus": must be bottom, center, left, none, right, or top} {TCL LOOKUP INDEX compound bogus}
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default {}
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the checkbutton.}
        description {
            A cursor name of Tk, such as `hand2` or `xterm`. A value that starts with `@` names a file. An empty value uses the cursor of the parent.
        }
        example {
            checkbutton .cursor -cursor hand2
            .cursor cget -cursor
        } hand2
        error {checkbutton .cursor2 -cursor nocursor} {bad cursor spec "nocursor"} {TK VALUE CURSOR}
    }
    option -disabledforeground {
        look {#888888 #b91c1c} -with {-text Agree -variable ::ref::off -state disabled}
        value COLOR
        type color
        default {#a3a3a3}
        dbname disabledForeground
        dbclass DisabledForeground
        summary {The text color while the state is disabled.}
        description {
            The color of the text while `-state` is `disabled`.
        }
        example {
            checkbutton .disabledforeground -disabledforeground {#336699}
            .disabledforeground cget -disabledforeground
        } {#336699}
        error {checkbutton .disabledforeground2 -disabledforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -font {
        look {TkDefaultFont TkFixedFont {Helvetica 16 bold}} -with {-text Agree -variable ::ref::off}
        value FONT
        type font
        default TkDefaultFont
        dbname font
        dbclass Font
        summary {The font of the text.}
        description {
            A font name, such as `TkDefaultFont`, or a font description, such as `{Helvetica 12 bold}`. A family that does not exist falls back to a font of the system.
        }
        example {
            checkbutton .font -font {Helvetica 12 bold}
            .font cget -font
        } {Helvetica 12 bold}
        error {checkbutton .font2 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE INTEGER} -tcl 8.6
        error {checkbutton .font2 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -foreground {
        look {#b91c1c #2563eb} -with {-text Agree -variable ::ref::off}
        value COLOR
        type color
        default {#000000}
        dbname foreground
        dbclass Foreground
        summary {The color of the text.}
        description {
            The color of the text. `-fg` is the same option. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            checkbutton .foreground -foreground {#336699}
            .foreground cget -foreground
        } {#336699}
        error {checkbutton .foreground2 -foreground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -height {
        look {0 2 3} -with {-text Agree -variable ::ref::off}
        value LINES
        type integer
        default 0
        dbname height
        dbclass Height
        summary {The height of the checkbutton in lines of text, or in pixels for an image.}
        description {
            For a checkbutton with text, the height in lines of the font. For a checkbutton with an image, the height in pixels. 0 makes the checkbutton as tall as its content.
        }
        example {
            checkbutton .height -height 5
            .height cget -height
        } 5
        error {checkbutton .height2 -height x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {checkbutton .height2 -height x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -highlightbackground {
        value COLOR
        type color
        default {#d9d9d9}
        dbname highlightBackground
        dbclass HighlightBackground
        summary {The color of the focus ring while the checkbutton has no focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the checkbutton does not have the focus. ztk draws the ring for a `-highlightthickness` that the script sets to a value other than the default. A value equal to the default draws no ring, unless the script also sets `-highlightbackground` or `-highlightcolor` to a color other than the default.
        }
        example {
            checkbutton .highlightbackground -highlightbackground {#336699}
            .highlightbackground cget -highlightbackground
        } {#336699}
        error {checkbutton .highlightbackground2 -highlightbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightcolor {
        value COLOR
        type color
        default {#000000}
        dbname highlightColor
        dbclass HighlightColor
        summary {The color of the focus ring while the checkbutton has the focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the checkbutton has the focus. ztk draws the ring for a `-highlightthickness` that the script sets to a value other than the default. A value equal to the default draws no ring, unless the script also sets `-highlightbackground` or `-highlightcolor` to a color other than the default.
        }
        example {
            checkbutton .highlightcolor -highlightcolor {#336699}
            .highlightcolor cget -highlightcolor
        } {#336699}
        error {checkbutton .highlightcolor2 -highlightcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightthickness {
        value DISTANCE
        type {screen distance}
        default 1
        dbname highlightThickness
        dbclass HighlightThickness
        summary {The width of the focus ring, in the look of Tk on X11.}
        description {
            The width of the ring around the checkbutton that shows the focus. The modern theme draws the focus with the stylesheet.
        }
        example {
            checkbutton .highlightthickness -highlightthickness 4
            .highlightthickness cget -highlightthickness
        } 4
        error {checkbutton .highlightthickness2 -highlightthickness x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {checkbutton .highlightthickness2 -highlightthickness x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -image {
        value TEXT
        type string
        default {}
        dbname image
        dbclass Image
        summary {An image to show in place of the text.}
        description {
            The name of an image of `image create`. With an image and `-compound none`, the checkbutton shows the image and no text.
        }
        example {
            image create photo pic -width 8 -height 8
            checkbutton .image -image pic
            .image cget -image
        } pic
        error {checkbutton .image2 -image noimage} {image "noimage" doesn't exist} {TK LOOKUP IMAGE noimage} -tcl 8.6
        error {checkbutton .image2 -image noimage} {image "noimage" does not exist} {TK LOOKUP IMAGE noimage} -tcl 9.1
    }
    option -indicatoron {
        look {1 0} -with {-text Agree -variable ::ref::off}
        value BOOLEAN
        type boolean
        default 1
        dbname indicatorOn
        dbclass IndicatorOn
        summary {Whether the checkbutton draws its indicator.}
        description {
            With a false value, the checkbutton draws no indicator.
        }
        example {
            checkbutton .indicatoron -text Bold
            checkbutton .indicatoron0 -text Bold -indicatoron 0
            expr {[winfo reqwidth .indicatoron0] < [winfo reqwidth .indicatoron]}
        } 1 -note {With no indicator, the checkbutton is narrower.}
        error {checkbutton .indicatoron2 -indicatoron maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -justify {
        look {left center right} -with {-text "Short\nA longer line" -variable ::ref::off}
        value SIDE
        type justification
        default center
        dbname justify
        dbclass Justify
        summary {The alignment of the lines of the text.}
        description {
            How the lines of a text with more than one line line up with each other. A text breaks into lines at each newline and at `-wraplength`.
        }
        values {left right center}
        example {
            checkbutton .justify -justify left
            .justify cget -justify
        } left
        error {checkbutton .justify2 -justify middle} {bad justification "middle": must be left, right, or center} {TCL LOOKUP INDEX justification middle}
    }
    option -offrelief {
        value RELIEF
        type relief
        default raised
        dbname offRelief
        dbclass OffRelief
        summary {The relief of the checkbutton with no indicator while it is not selected.}
        description {
            With `-indicatoron 0`, Tk draws a checkbutton that is not selected with this relief. ztk stores the value with no effect.
        }
        values {flat groove raised ridge solid sunken}
        example {
            checkbutton .offrelief -offrelief groove
            .offrelief cget -offrelief
        } groove
        error {checkbutton .offrelief2 -offrelief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -offvalue {
        value TEXT
        type string
        default 0
        dbname offValue
        dbclass Value
        summary {The value of the variable while the checkbutton is not selected.}
        description {
            `deselect` and a click to off set the variable to this value.
        }
        example {
            checkbutton .offvalue -offvalue no -variable reply
            .offvalue deselect
            set reply
        } no
        noerrors {Each string is a valid value.}
    }
    option -onvalue {
        value TEXT
        type string
        default 1
        dbname onValue
        dbclass Value
        summary {The value of the variable while the checkbutton is selected.}
        description {
            `select` and a click to on set the variable to this value.
        }
        example {
            checkbutton .onvalue -onvalue yes -variable answer
            .onvalue select
            set answer
        } yes
        noerrors {Each string is a valid value.}
    }
    option -overrelief {
        value RELIEF
        type relief
        default {}
        dbname overRelief
        dbclass OverRelief
        summary {The relief of the checkbutton while the pointer is over it.}
        description {
            An empty value keeps the relief of `-relief`. ztk stores the value with no effect.
        }
        values {flat groove raised ridge solid sunken}
        example {
            checkbutton .overrelief -overrelief groove
            .overrelief cget -overrelief
        } groove
        error {checkbutton .overrelief2 -overrelief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy} -tcl 8.6
        error {checkbutton .overrelief2 -overrelief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, sunken, or ""} {TCL LOOKUP INDEX relief bumpy} -tcl 9.1
    }
    option -padx {
        look {1 4 16} -with {-text Agree -variable ::ref::off}
        value DISTANCE
        type {screen distance}
        default 0
        dbname padX
        dbclass Pad
        summary {The space at the left and the right of the content.}
        description {
            The default 0 leaves the padding to the theme, and a value of the script replaces the padding of the theme at both sides.
        }
        example {
            checkbutton .padx -padx 4
            .padx cget -padx
        } 4
        error {checkbutton .padx2 -padx x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {checkbutton .padx2 -padx x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -pady {
        look {1 2 10} -with {-text Agree -variable ::ref::off}
        value DISTANCE
        type {screen distance}
        default 0
        dbname padY
        dbclass Pad
        summary {The space above and below the content.}
        description {
            The default 0 leaves the padding to the theme, and a value of the script replaces the padding of the theme above and below.
        }
        example {
            checkbutton .pady -pady 4
            .pady cget -pady
        } 4
        error {checkbutton .pady2 -pady x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {checkbutton .pady2 -pady x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -relief {
        look {flat raised sunken groove ridge solid} -with {-text Agree -variable ::ref::off -borderwidth 4} -note {The modern theme draws each relief but `flat` with the same border.}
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
            checkbutton .relief -relief groove
            .relief cget -relief
        } groove
        error {checkbutton .relief2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -selectcolor {
        value COLOR
        type color
        default {#ffffff}
        dbname selectColor
        dbclass Background
        summary {The background color of the indicator while the checkbutton is selected.}
        description {
            The fill of the indicator while the checkbutton is selected. A value that the script sets, other than the default, fills the indicator, and the mark is black or white, whichever shows on the fill. A value equal to the default keeps the look of the theme. With no value of the script, the theme gives the color of the indicator.
        }
        example {
            checkbutton .selectcolor -selectcolor {#336699}
            .selectcolor cget -selectcolor
        } {#336699}
        error {checkbutton .selectcolor2 -selectcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -selectimage {
        value TEXT
        type string
        default {}
        dbname selectImage
        dbclass SelectImage
        summary {The image to show while the checkbutton is selected.}
        description {
            In Tk, a checkbutton with an `-image` shows this image in place of `-image` while it is selected.
        }
        example {
            image create photo pic -width 8 -height 8
            checkbutton .selectimage -selectimage pic
            .selectimage cget -selectimage
        } pic
        error {checkbutton .selectimage2 -selectimage noimage} {image "noimage" doesn't exist} {TK LOOKUP IMAGE noimage} -tcl 8.6
        error {checkbutton .selectimage2 -selectimage noimage} {image "noimage" does not exist} {TK LOOKUP IMAGE noimage} -tcl 9.1
    }
    option -state {
        look {normal active disabled} -with {-text Agree -variable ::ref::off}
        value STATE
        type state
        default normal
        dbname state
        dbclass State
        summary {The state of the checkbutton: normal, active, or disabled.}
        description {
            `disabled` draws the text with `-disabledforeground`, and a click or `invoke` has no effect. `active` uses the colors of `-activebackground` and `-activeforeground`. `select`, `deselect`, and `toggle` change the variable in each state.
        }
        values {active disabled normal}
        example {
            checkbutton .state -state disabled
            .state cget -state
        } disabled
        error {checkbutton .state2 -state busy} {bad state "busy": must be active, disabled, or normal} {TCL LOOKUP INDEX state busy}
    }
    option -takefocus {
        value TEXT
        type string
        default {}
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the checkbutton.}
        description {
            `1` puts the checkbutton in the order of the Tab key, and `0` leaves it out. An empty value uses the default rule of Tk for the widget. In Tk the value can also be a script, and its result is the answer. ztk stores each value with no check.
        }
        example {
            checkbutton .takefocus -takefocus 1
            .takefocus cget -takefocus
        } 1
        noerrors {ztk stores each value of the option with no check.}
    }
    option -text {
        look {Agree {Agree and more}} -with {-variable ::ref::off}
        value TEXT
        type string
        default {}
        dbname text
        dbclass Text
        summary {The text of the checkbutton.}
        description {
            The text that the checkbutton shows. A newline starts a new line.
        }
        example {
            checkbutton .text -text Save
            .text cget -text
        } Save
        noerrors {Each string is a valid text.}
    }
    option -textvariable {
        value VAR
        type {variable name}
        default {}
        dbname textVariable
        dbclass Variable
        summary {A global variable whose value is the text of the checkbutton.}
        description {
            The checkbutton shows the value of the global variable VAR, and changes its text when the variable changes. The variable stays after the checkbutton is destroyed.
        }
        example {
            checkbutton .textvariable -textvariable v
            .textvariable cget -textvariable
        } v
        noerrors {Each name is a valid variable name.}
    }
    option -tristateimage {
        value TEXT
        type string
        default {}
        dbname tristateImage
        dbclass TristateImage
        summary {The image to show in the tristate.}
        description {
            With an `-image`, Tk shows this image while the variable has the value of `-tristatevalue`.
        }
        example {
            image create photo pic -width 8 -height 8
            checkbutton .tristateimage -tristateimage pic
            .tristateimage cget -tristateimage
        } pic
        error {checkbutton .tristateimage2 -tristateimage noimage} {image "noimage" doesn't exist} {TK LOOKUP IMAGE noimage} -tcl 8.6
        error {checkbutton .tristateimage2 -tristateimage noimage} {image "noimage" does not exist} {TK LOOKUP IMAGE noimage} -tcl 9.1
    }
    option -tristatevalue {
        value TEXT
        type string
        default {}
        dbname tristateValue
        dbclass TristateValue
        summary {The value of the variable that puts the checkbutton in the tristate.}
        description {
            When the variable has this value, the checkbutton shows the tristate: neither on nor off.
        }
        example {
            checkbutton .tristatevalue -tristatevalue maybe
            .tristatevalue cget -tristatevalue
        } maybe
        noerrors {Each string is a valid value.}
    }
    option -underline {
        value N
        type integer
        default -1
        dbname underline
        dbclass Underline
        summary {The index of a character of the text to underline, for a keyboard shortcut.}
        description {
            The index from 0 of the character of `-text` to underline. -1 underlines no character.
        }
        example {
            checkbutton .underline -underline 5
            .underline cget -underline
        } 5
        error {checkbutton .underline2 -underline x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {checkbutton .underline2 -underline x} {bad index "x": must be integer?[+-]integer?, end?[+-]integer?, or ""} NONE -tcl 9.1
    }
    option -variable {
        value VAR
        type {variable name}
        default {}
        dbname variable
        dbclass Variable
        summary {The global variable that holds the value of the checkbutton.}
        description {
            The variable has the value of `-onvalue` while the checkbutton is selected, and of `-offvalue` while it is not. The default is a global variable with the last part of the path name, so `.bold` uses `bold`. A change of the variable changes the checkbutton. When the variable has no value, the checkbutton sets it to `-offvalue`.
        }
        example {
            checkbutton .variable -variable wrap
            .variable select
            set wrap
        } 1
        example {
            checkbutton .italic
            .italic cget -variable
        } italic -note {The default variable.}
        noerrors {Each name is a valid variable name.}
    }
    option -width {
        look {0 8 14} -with {-text Agree -variable ::ref::off}
        value CHARS
        type integer
        default 0
        dbname width
        dbclass Width
        summary {The width of the checkbutton in characters of the font, or in pixels for an image.}
        description {
            For a checkbutton with text, the width in average characters of the font. For a checkbutton with an image, the width in pixels. 0 makes the checkbutton as wide as its content.
        }
        example {
            checkbutton .width -width 5
            .width cget -width
        } 5
        error {checkbutton .width2 -width x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {checkbutton .width2 -width x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -wraplength {
        value DISTANCE
        type {screen distance}
        default 0
        dbname wrapLength
        dbclass WrapLength
        summary {The longest line of the text before it breaks into a new line.}
        description {
            A text longer than this distance breaks at a space into more lines. A word that is wider than the distance breaks after a hyphen of it, or at a zero-width space (U+200B), and else at a letter. 0 breaks no line.
        }
        example {
            checkbutton .wraplength -wraplength 4
            .wraplength cget -wraplength
        } 4
        error {checkbutton .wraplength2 -wraplength x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {checkbutton .wraplength2 -wraplength x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }

    subcommand deselect {
        synopsis {PATHNAME deselect}
        summary {Turns the checkbutton off.}
        description {
            Sets the variable to `-offvalue`. It runs no `-command`, and it works also with `-state disabled`.
        }
        returns {An empty string.}
        see {{checkbutton select} {checkbutton toggle}}
        example {
            checkbutton .ds -variable ds
            .ds select
            .ds deselect
            set ds
        } 0
        error {checkbutton .ds2; .ds2 deselect x} {wrong # args: should be ".ds2 deselect"} {TCL WRONGARGS}
    }

    subcommand flash {
        synopsis {PATHNAME flash}
        summary {Flashes the checkbutton between its active and normal colors.}
        description {
            In Tk, `flash` shows the checkbutton a few times in its active and its normal colors and then returns. In ztk the command shows no change. It runs no script.
        }
        returns {An empty string.}
        see {{checkbutton invoke}}
        example {
            checkbutton .fl
            .fl flash
        } {}
        error {checkbutton .fl2; .fl2 flash now} {wrong # args: should be ".fl2 flash"} {TCL WRONGARGS}
    }

    subcommand invoke {
        synopsis {PATHNAME invoke}
        summary {Changes the state of the checkbutton and runs its command, as a click does.}
        description {
            Turns the checkbutton on when it is off and off when it is on, and then runs the `-command` script at the global level. A checkbutton with `-state disabled` keeps its state and gives an empty string. An error of the script is the error of `invoke`.
        }
        returns {The result of the `-command` script, or an empty string.}
        see {{checkbutton toggle} {checkbutton configure}}
        example {
            checkbutton .iv -variable iv -command {list on $iv}
            .iv invoke
        } {on 1}
        example {
            checkbutton .iv2 -variable iv2 -state disabled
            .iv2 invoke
            set iv2
        } 0
        error {checkbutton .iv3; .iv3 invoke x} {wrong # args: should be ".iv3 invoke"} {TCL WRONGARGS}
        error {checkbutton .iv4 -command {error boom}; .iv4 invoke} {boom} {NONE}
    }

    subcommand select {
        synopsis {PATHNAME select}
        summary {Turns the checkbutton on.}
        description {
            Sets the variable to `-onvalue`. It runs no `-command`, and it works also with `-state disabled`.
        }
        returns {An empty string.}
        see {{checkbutton deselect} {checkbutton toggle}}
        example {
            checkbutton .sl -variable sl -onvalue yes
            .sl select
            set sl
        } yes
        error {checkbutton .sl2; .sl2 select x} {wrong # args: should be ".sl2 select"} {TCL WRONGARGS}
    }

    subcommand toggle {
        synopsis {PATHNAME toggle}
        summary {Turns the checkbutton on when it is off, and off when it is on.}
        description {
            Changes the variable between `-onvalue` and `-offvalue`. It runs no `-command`, and it works also with `-state disabled`.
        }
        returns {An empty string.}
        see {{checkbutton invoke}}
        example {
            checkbutton .tg -variable tg
            .tg toggle
            set tg
        } 1
        error {checkbutton .tg2; .tg2 toggle x} {wrong # args: should be ".tg2 toggle"} {TCL WRONGARGS}
    }

    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the checkbutton.}
        description {
            Gives the value of OPTION, with its full name or a short form such as `-bg`.
        }
        returns {The value of the option.}
        see {{checkbutton configure}}
        example {
            checkbutton .cg -text Bold
            .cg cget -text
        } Bold
        error {checkbutton .cg2; .cg2 cget -foo} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
        error {checkbutton .cg3; .cg3 cget} {wrong # args: should be ".cg3 cget option"} {TCL WRONGARGS}
    }

    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the checkbutton.}
        description {
            With no argument, gives a list with an entry for each option. With one OPTION, gives its entry: the option, its database name, its database class, the default, and the value. A short form such as `-bd` has the entry `{-bd -borderwidth}`.

            With pairs of options and values, sets each option in order and gives an empty string. A bad value stops at that option with an error.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{checkbutton cget}}
        example {
            checkbutton .cf
            .cf configure -onvalue
        } {-onvalue onValue Value 1 1}
        example {
            checkbutton .cf2
            llength [.cf2 configure]
        } 41
        error {checkbutton .cf3; .cf3 configure -text a -font} {value for "-font" missing} {TK VALUE_MISSING}
        error {checkbutton .cf4; .cf4 configure -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    }
}
