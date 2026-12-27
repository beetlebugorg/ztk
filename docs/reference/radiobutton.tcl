# The widget reference: radiobutton. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command radiobutton {
    area widgets
    kind widget
    since 1.0.0-beta.1
    synopsis {radiobutton PATHNAME ?OPTION VALUE ...?}
    summary {Makes a radiobutton: one button of a group in which the user selects one choice.}
    description {
        Makes a radiobutton widget with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. The radiobuttons with the same `-variable` make a group. A click on a radiobutton sets the variable to its `-value` and runs its `-command`, and the other radiobuttons of the group show as not selected.

        The variable and the group stay equal: a script that sets the variable selects the radiobutton with that value. A value of no radiobutton leaves each radiobutton of the group not selected, and the value of `-tristatevalue` shows the tristate.

        The parent of PATHNAME must exist, and PATHNAME must not. A radiobutton is a `Radiobutton` in CSS and for the option database, and `ztk::class` gives it a style class for a stylesheet. The style class `segmented` draws the radiobuttons of a row as one control with no indicator.

        The theme draws the border, the padding, and the indicator, so `-borderwidth`, `-padx`, and `-pady` default to 0, and a value of the script overrides the theme.
    }
    returns {PATHNAME.}
    difference {An error of a wrong count of arguments of `deselect` has the `-errorcode` `NONE`. Tk 8.6.16 gives `TCL WRONGARGS`.}
    difference {`-offrelief` and `-overrelief` are stored with no effect. The theme gives the look of the indicator, and a `-selectcolor` of the script fills it while the radiobutton is selected.}
    difference {`flash` gives an empty result and shows no change in ztk.}
    difference {The theme gives the border and the padding, so `-borderwidth`, `-padx`, and `-pady` default to 0. In Tk 8.6.16 the defaults are 1.}
    see {checkbutton button label {radiobutton invoke} {radiobutton configure}}
    binding <Enter> {The pointer is over the button: it shows the active colors.}
    binding <Leave> {The pointer leaves the button, and the active colors go.}
    binding <Button-1> {A press sets the variable to the `-value` of the button and runs the `-command` script at once, as `invoke` does. A press on a disabled button changes no value.}
    binding <Key-space> {Sets the variable to the `-value` of the button and runs the `-command` script, as `invoke` does.}
    binding <Key-Return> {The same as the space key.}
    event <<Invoke>> {The same as the space key. `event generate .r <<Invoke>>` sends it.}
    difference {A press of button 1 changes the value. In Tk 8.6.16 the release changes it, and a release away from the button changes no value.}
    example {
        radiobutton .small -text Small -variable size -value small
        radiobutton .large -text Large -variable size -value large
        .large invoke
        set size
    } large
    example {
        radiobutton .red -text Red -variable color -value red
        set color red
        .red cget -value
    } red
    example {winfo class [radiobutton .go]} Radiobutton
    error {radiobutton .x -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        radiobutton .twice
        radiobutton .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {radiobutton .no.b} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {radiobutton} {wrong # args: should be "radiobutton pathName ?-option value ...?"} {TCL WRONGARGS}
    option -activebackground {
        look {#ececec #fde68a} -with {-text Small -variable ::ref::off -value 1 -state active}
        value COLOR
        type color
        default {#ececec}
        dbname activeBackground
        dbclass Foreground
        summary {The background color of the active state, in the look of Tk on X11.}
        description {
            The background of the radiobutton while the pointer is over it or its state is `active`. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            radiobutton .activebackground -activebackground {#336699}
            .activebackground cget -activebackground
        } {#336699}
        error {radiobutton .activebackground2 -activebackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -activeforeground {
        look {#888888 #b91c1c} -with {-text Small -variable ::ref::off -value 1 -state active}
        value COLOR
        type color
        default {#000000}
        dbname activeForeground
        dbclass Background
        summary {The text color of the active state, in the look of Tk on X11.}
        description {
            The color of the text while the pointer is over the radiobutton or its state is `active`.
        }
        example {
            radiobutton .activeforeground -activeforeground {#336699}
            .activeforeground cget -activeforeground
        } {#336699}
        error {radiobutton .activeforeground2 -activeforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -anchor {
        look {w center e} -with {-text Small -variable ::ref::off -value 1 -width 14}
        value ANCHOR
        type anchor
        default center
        dbname anchor
        dbclass Anchor
        summary {The place of the content in a radiobutton larger than it.}
        description {
            When the radiobutton is larger than its text or image, the anchor puts the content at that side or corner. `center` puts it in the middle.
        }
        values {n ne e se s sw w nw center}
        example {
            radiobutton .anchor -anchor w
            .anchor cget -anchor
        } w
        error {radiobutton .anchor2 -anchor middle} {bad anchor "middle": must be n, ne, e, se, s, sw, w, nw, or center} {TCL LOOKUP INDEX anchor middle}
    }
    option -background {
        look {#fde68a #bfdbfe} -with {-text Small -variable ::ref::off -value 1}
        value COLOR
        type color
        default {#d9d9d9}
        dbname background
        dbclass Background
        summary {The background color of the radiobutton.}
        description {
            The color behind the content. `-bg` is the same option. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`. With no text color from the script, from `-foreground`, a rule, or the option database, ztk draws the text black or white when the color of the theme has less than 4.5 to 1 on this color; Tk keeps the foreground ([Differences from Tk](differences/)).
        }
        example {
            radiobutton .background -background {#336699}
            .background cget -background
        } {#336699}
        error {radiobutton .background2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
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
            radiobutton .bitmap -bitmap error
            .bitmap cget -bitmap
        } error
        error {radiobutton .bitmap2 -bitmap nobitmap} {bitmap "nobitmap" not defined} {TK LOOKUP BITMAP nobitmap}
    }
    option -borderwidth {
        look {0 1 4} -with {-text Small -variable ::ref::off -value 1 -relief solid}
        value DISTANCE
        type {screen distance}
        default 0
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border of the radiobutton.}
        description {
            The width of the border around the radiobutton. `-bd` is the same option. The default 0 leaves the border to the theme, and a value of the script replaces it. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            radiobutton .borderwidth -borderwidth 4
            .borderwidth cget -borderwidth
        } 4
        error {radiobutton .borderwidth2 -borderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {radiobutton .borderwidth2 -borderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -command {
        value SCRIPT
        type script
        default {}
        dbname command
        dbclass Command
        summary {A script that runs when the user clicks the radiobutton.}
        description {
            The script runs at the global level after the radiobutton changes its variable. `invoke` runs it too.
        }
        example {
            radiobutton .command -command {set ::done 1}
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
            With `none`, a radiobutton with an `-image` shows only the image. Each other value shows the image and the text, with the image at that side of the text, or under the text with `center`.
        }
        values {bottom center left none right top}
        example {
            radiobutton .compound -compound bottom
            .compound cget -compound
        } bottom
        error {radiobutton .compound2 -compound bogus} {bad compound "bogus": must be bottom, center, left, none, right, or top} {TCL LOOKUP INDEX compound bogus}
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default {}
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the radiobutton.}
        description {
            A cursor name of Tk, such as `hand2` or `xterm`. A value that starts with `@` names a file. An empty value uses the cursor of the parent.
        }
        example {
            radiobutton .cursor -cursor hand2
            .cursor cget -cursor
        } hand2
        error {radiobutton .cursor2 -cursor nocursor} {bad cursor spec "nocursor"} {TK VALUE CURSOR}
    }
    option -disabledforeground {
        look {#888888 #b91c1c} -with {-text Small -variable ::ref::off -value 1 -state disabled}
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
            radiobutton .disabledforeground -disabledforeground {#336699}
            .disabledforeground cget -disabledforeground
        } {#336699}
        error {radiobutton .disabledforeground2 -disabledforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -font {
        look {TkDefaultFont TkFixedFont {Helvetica 16 bold}} -with {-text Small -variable ::ref::off -value 1}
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
            radiobutton .font -font {Helvetica 12 bold}
            .font cget -font
        } {Helvetica 12 bold}
        error {radiobutton .font2 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE INTEGER} -tcl 8.6
        error {radiobutton .font2 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -foreground {
        look {#b91c1c #2563eb} -with {-text Small -variable ::ref::off -value 1}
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
            radiobutton .foreground -foreground {#336699}
            .foreground cget -foreground
        } {#336699}
        error {radiobutton .foreground2 -foreground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -height {
        look {0 2 3} -with {-text Small -variable ::ref::off -value 1}
        value LINES
        type integer
        default 0
        dbname height
        dbclass Height
        summary {The height of the radiobutton in lines of text, or in pixels for an image.}
        description {
            For a radiobutton with text, the height in lines of the font. For a radiobutton with an image, the height in pixels. 0 makes the radiobutton as tall as its content.
        }
        example {
            radiobutton .height -height 5
            .height cget -height
        } 5
        error {radiobutton .height2 -height x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {radiobutton .height2 -height x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -highlightbackground {
        value COLOR
        type color
        default {#d9d9d9}
        dbname highlightBackground
        dbclass HighlightBackground
        summary {The color of the focus ring while the radiobutton has no focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the radiobutton does not have the focus. ztk draws the ring for a `-highlightthickness` that the script sets to a value other than the default. A value equal to the default draws no ring, unless the script also sets `-highlightbackground` or `-highlightcolor` to a color other than the default.
        }
        example {
            radiobutton .highlightbackground -highlightbackground {#336699}
            .highlightbackground cget -highlightbackground
        } {#336699}
        error {radiobutton .highlightbackground2 -highlightbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightcolor {
        value COLOR
        type color
        default {#000000}
        dbname highlightColor
        dbclass HighlightColor
        summary {The color of the focus ring while the radiobutton has the focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the radiobutton has the focus. ztk draws the ring for a `-highlightthickness` that the script sets to a value other than the default. A value equal to the default draws no ring, unless the script also sets `-highlightbackground` or `-highlightcolor` to a color other than the default.
        }
        example {
            radiobutton .highlightcolor -highlightcolor {#336699}
            .highlightcolor cget -highlightcolor
        } {#336699}
        error {radiobutton .highlightcolor2 -highlightcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightthickness {
        value DISTANCE
        type {screen distance}
        default 1
        dbname highlightThickness
        dbclass HighlightThickness
        summary {The width of the focus ring, in the look of Tk on X11.}
        description {
            The width of the ring around the radiobutton that shows the focus. The modern theme draws the focus with the stylesheet.
        }
        example {
            radiobutton .highlightthickness -highlightthickness 4
            .highlightthickness cget -highlightthickness
        } 4
        error {radiobutton .highlightthickness2 -highlightthickness x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {radiobutton .highlightthickness2 -highlightthickness x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -image {
        value TEXT
        type string
        default {}
        dbname image
        dbclass Image
        summary {An image to show in place of the text.}
        description {
            The name of an image of `image create`. With an image and `-compound none`, the radiobutton shows the image and no text.
        }
        example {
            image create photo pic -width 8 -height 8
            radiobutton .image -image pic
            .image cget -image
        } pic
        error {radiobutton .image2 -image noimage} {image "noimage" doesn't exist} {TK LOOKUP IMAGE noimage} -tcl 8.6
        error {radiobutton .image2 -image noimage} {image "noimage" does not exist} {TK LOOKUP IMAGE noimage} -tcl 9.1
    }
    option -indicatoron {
        look {1 0} -with {-text Small -variable ::ref::off -value 1}
        value BOOLEAN
        type boolean
        default 1
        dbname indicatorOn
        dbclass IndicatorOn
        summary {Whether the radiobutton draws its indicator.}
        description {
            With a false value, the radiobutton draws no indicator.
        }
        example {
            radiobutton .indicatoron -indicatoron 0
            .indicatoron cget -indicatoron
        } 0
        error {radiobutton .indicatoron2 -indicatoron maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -justify {
        look {left center right} -with {-text "Short\nA longer line" -variable ::ref::off -value 1}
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
            radiobutton .justify -justify left
            .justify cget -justify
        } left
        error {radiobutton .justify2 -justify middle} {bad justification "middle": must be left, right, or center} {TCL LOOKUP INDEX justification middle}
    }
    option -offrelief {
        value RELIEF
        type relief
        default raised
        dbname offRelief
        dbclass OffRelief
        summary {The relief of the radiobutton with no indicator while it is not selected.}
        description {
            With `-indicatoron 0`, Tk draws a radiobutton that is not selected with this relief. ztk stores the value with no effect.
        }
        values {flat groove raised ridge solid sunken}
        example {
            radiobutton .offrelief -offrelief groove
            .offrelief cget -offrelief
        } groove
        error {radiobutton .offrelief2 -offrelief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -overrelief {
        value RELIEF
        type relief
        default {}
        dbname overRelief
        dbclass OverRelief
        summary {The relief of the radiobutton while the pointer is over it.}
        description {
            An empty value keeps the relief of `-relief`. ztk stores the value with no effect.
        }
        values {flat groove raised ridge solid sunken}
        example {
            radiobutton .overrelief -overrelief groove
            .overrelief cget -overrelief
        } groove
        error {radiobutton .overrelief2 -overrelief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy} -tcl 8.6
        error {radiobutton .overrelief2 -overrelief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, sunken, or ""} {TCL LOOKUP INDEX relief bumpy} -tcl 9.1
    }
    option -padx {
        look {1 4 16} -with {-text Small -variable ::ref::off -value 1}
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
            radiobutton .padx -padx 4
            .padx cget -padx
        } 4
        error {radiobutton .padx2 -padx x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {radiobutton .padx2 -padx x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -pady {
        look {1 2 10} -with {-text Small -variable ::ref::off -value 1}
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
            radiobutton .pady -pady 4
            .pady cget -pady
        } 4
        error {radiobutton .pady2 -pady x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {radiobutton .pady2 -pady x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -relief {
        look {flat raised sunken groove ridge solid} -with {-text Small -variable ::ref::off -value 1 -borderwidth 4} -note {The modern theme draws each relief but `flat` with the same border.}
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
            radiobutton .relief -relief groove
            .relief cget -relief
        } groove
        error {radiobutton .relief2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -selectcolor {
        value COLOR
        type color
        default {#ffffff}
        dbname selectColor
        dbclass Background
        summary {The background color of the indicator while the radiobutton is selected.}
        description {
            The fill of the indicator while the radiobutton is selected. A value that the script sets, other than the default, fills the indicator, and the mark is black or white, whichever shows on the fill. A value equal to the default keeps the look of the theme. With no value of the script, the theme gives the color of the indicator.
        }
        example {
            radiobutton .selectcolor -selectcolor {#336699}
            .selectcolor cget -selectcolor
        } {#336699}
        error {radiobutton .selectcolor2 -selectcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -selectimage {
        value TEXT
        type string
        default {}
        dbname selectImage
        dbclass SelectImage
        summary {The image to show while the radiobutton is selected.}
        description {
            In Tk, a radiobutton with an `-image` shows this image in place of `-image` while it is selected.
        }
        example {
            image create photo pic -width 8 -height 8
            radiobutton .selectimage -selectimage pic
            .selectimage cget -selectimage
        } pic
        error {radiobutton .selectimage2 -selectimage noimage} {image "noimage" doesn't exist} {TK LOOKUP IMAGE noimage} -tcl 8.6
        error {radiobutton .selectimage2 -selectimage noimage} {image "noimage" does not exist} {TK LOOKUP IMAGE noimage} -tcl 9.1
    }
    option -state {
        look {normal active disabled} -with {-text Small -variable ::ref::off -value 1}
        value STATE
        type state
        default normal
        dbname state
        dbclass State
        summary {The state of the radiobutton: normal, active, or disabled.}
        description {
            `disabled` draws the text with `-disabledforeground`, and a click or `invoke` has no effect. `active` uses the colors of `-activebackground` and `-activeforeground`. `select` changes the variable in each state.
        }
        values {active disabled normal}
        example {
            radiobutton .state -state disabled
            .state cget -state
        } disabled
        error {radiobutton .state2 -state busy} {bad state "busy": must be active, disabled, or normal} {TCL LOOKUP INDEX state busy}
    }
    option -takefocus {
        value TEXT
        type string
        default {}
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the radiobutton.}
        description {
            `1` puts the radiobutton in the order of the Tab key, and `0` leaves it out. An empty value uses the default rule of Tk for the widget. In Tk the value can also be a script, and its result is the answer. ztk stores each value with no check.
        }
        example {
            radiobutton .takefocus -takefocus 1
            .takefocus cget -takefocus
        } 1
        noerrors {ztk stores each value of the option with no check.}
    }
    option -text {
        look {Small {Small and more}} -with {-variable ::ref::off -value 1}
        value TEXT
        type string
        default {}
        dbname text
        dbclass Text
        summary {The text of the radiobutton.}
        description {
            The text that the radiobutton shows. A newline starts a new line.
        }
        example {
            radiobutton .text -text Save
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
        summary {A global variable whose value is the text of the radiobutton.}
        description {
            The radiobutton shows the value of the global variable VAR, and changes its text when the variable changes. The variable stays after the radiobutton is destroyed.
        }
        example {
            radiobutton .textvariable -textvariable v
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
            radiobutton .tristateimage -tristateimage pic
            .tristateimage cget -tristateimage
        } pic
        error {radiobutton .tristateimage2 -tristateimage noimage} {image "noimage" doesn't exist} {TK LOOKUP IMAGE noimage} -tcl 8.6
        error {radiobutton .tristateimage2 -tristateimage noimage} {image "noimage" does not exist} {TK LOOKUP IMAGE noimage} -tcl 9.1
    }
    option -tristatevalue {
        value TEXT
        type string
        default {}
        dbname tristateValue
        dbclass TristateValue
        summary {The value of the variable that puts the radiobutton in the tristate.}
        description {
            When the variable has this value, the radiobutton shows the tristate: neither on nor off.
        }
        example {
            radiobutton .tristatevalue -tristatevalue maybe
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
            radiobutton .underline -underline 5
            .underline cget -underline
        } 5
        error {radiobutton .underline2 -underline x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {radiobutton .underline2 -underline x} {bad index "x": must be integer?[+-]integer?, end?[+-]integer?, or ""} NONE -tcl 9.1
    }
    option -value {
        value TEXT
        type string
        default {}
        dbname value
        dbclass Value
        summary {The value of the variable while the radiobutton is selected.}
        description {
            `select` and a click set the variable to this value. Each radiobutton of a group has a different value.
        }
        example {
            radiobutton .value -value red -variable color
            .value select
            set color
        } red
        noerrors {Each string is a valid value.}
    }
    option -variable {
        value VAR
        type {variable name}
        default selectedButton
        dbname variable
        dbclass Variable
        summary {The global variable that the radiobuttons of one group share.}
        description {
            The radiobutton is selected while the variable has the value of `-value`. The radiobuttons with the same variable make one group, so the selection of one radiobutton deselects the others. The default variable is `selectedButton`. When the variable has no value, the radiobutton sets it to an empty string.
        }
        example {
            radiobutton .variable -variable size -value small
            radiobutton .variable2 -variable size -value large
            .variable2 invoke
            set size
        } large
        example {
            radiobutton .variable3
            .variable3 cget -variable
        } selectedButton -note {The default variable.}
        noerrors {Each name is a valid variable name.}
    }
    option -width {
        look {0 8 14} -with {-text Small -variable ::ref::off -value 1}
        value CHARS
        type integer
        default 0
        dbname width
        dbclass Width
        summary {The width of the radiobutton in characters of the font, or in pixels for an image.}
        description {
            For a radiobutton with text, the width in average characters of the font. For a radiobutton with an image, the width in pixels. 0 makes the radiobutton as wide as its content.
        }
        example {
            radiobutton .width -width 5
            .width cget -width
        } 5
        error {radiobutton .width2 -width x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {radiobutton .width2 -width x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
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
            radiobutton .wraplength -wraplength 4
            .wraplength cget -wraplength
        } 4
        error {radiobutton .wraplength2 -wraplength x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {radiobutton .wraplength2 -wraplength x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }

    subcommand deselect {
        synopsis {PATHNAME deselect}
        summary {Deselects the radiobutton when it is selected.}
        description {
            When the variable has the `-value` of the radiobutton, sets the variable to an empty string. When another radiobutton of the group is selected, the variable keeps its value. It runs no `-command`.
        }
        returns {An empty string.}
        see {{radiobutton select}}
        example {
            radiobutton .ds -variable ds -value a
            .ds select
            .ds deselect
            set ds
        } {}
        example {
            radiobutton .dsa -variable dg -value a
            radiobutton .dsb -variable dg -value b
            .dsb select
            .dsa deselect
            set dg
        } b -note {The selected radiobutton is .dsb, so the value stays.}
        error {radiobutton .ds2; .ds2 deselect x} {wrong # args: should be ".ds2 deselect"} {TCL WRONGARGS}
    }

    subcommand flash {
        synopsis {PATHNAME flash}
        summary {Flashes the radiobutton between its active and normal colors.}
        description {
            In Tk, `flash` shows the radiobutton a few times in its active and its normal colors and then returns. In ztk the command shows no change. It runs no script.
        }
        returns {An empty string.}
        see {{radiobutton invoke}}
        example {
            radiobutton .fl
            .fl flash
        } {}
        error {radiobutton .fl2; .fl2 flash now} {wrong # args: should be ".fl2 flash"} {TCL WRONGARGS}
    }

    subcommand invoke {
        synopsis {PATHNAME invoke}
        summary {Selects the radiobutton and runs its command, as a click does.}
        description {
            Sets the variable to `-value`, and then runs the `-command` script at the global level. A radiobutton with `-state disabled` keeps its state and gives an empty string. An error of the script is the error of `invoke`.
        }
        returns {The result of the `-command` script, or an empty string.}
        see {{radiobutton select} {radiobutton configure}}
        example {
            radiobutton .iv -variable iv -value small -command {list size $iv}
            .iv invoke
        } {size small}
        example {
            radiobutton .iv2 -variable iv2 -value a -state disabled
            .iv2 invoke
            set iv2
        } {}
        error {radiobutton .iv3; .iv3 invoke x} {wrong # args: should be ".iv3 invoke"} {TCL WRONGARGS}
        error {radiobutton .iv4 -command {error boom}; .iv4 invoke} {boom} {NONE}
    }

    subcommand select {
        synopsis {PATHNAME select}
        summary {Selects the radiobutton.}
        description {
            Sets the variable to `-value`, so the other radiobuttons of the group are not selected. It runs no `-command`, and it works also with `-state disabled`.
        }
        returns {An empty string.}
        see {{radiobutton deselect}}
        example {
            radiobutton .sl -variable sl -value yes
            .sl select
            set sl
        } yes
        error {radiobutton .sl2; .sl2 select x} {wrong # args: should be ".sl2 select"} {TCL WRONGARGS}
    }

    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the radiobutton.}
        description {
            Gives the value of OPTION, with its full name or a short form such as `-bg`.
        }
        returns {The value of the option.}
        see {{radiobutton configure}}
        example {
            radiobutton .cg -text Bold
            .cg cget -text
        } Bold
        error {radiobutton .cg2; .cg2 cget -foo} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
        error {radiobutton .cg3; .cg3 cget} {wrong # args: should be ".cg3 cget option"} {TCL WRONGARGS}
    }

    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the radiobutton.}
        description {
            With no argument, gives a list with an entry for each option. With one OPTION, gives its entry: the option, its database name, its database class, the default, and the value. A short form such as `-bd` has the entry `{-bd -borderwidth}`.

            With pairs of options and values, sets each option in order and gives an empty string. A bad value stops at that option with an error.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{radiobutton cget}}
        example {
            radiobutton .cf -value a
            .cf configure -value
        } {-value value Value {} a}
        example {
            radiobutton .cf2
            llength [.cf2 configure]
        } 40
        error {radiobutton .cf3; .cf3 configure -text a -font} {value for "-font" missing} {TK VALUE_MISSING}
        error {radiobutton .cf4; .cf4 configure -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    }
}
