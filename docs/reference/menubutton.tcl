# The widget reference: menubutton. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command menubutton {
    area widgets
    kind widget
    since 1.0.0-beta.1
    synopsis {menubutton PATHNAME ?OPTION VALUE ...?}
    summary {Makes a menubutton: a button that opens a menu.}
    description {
        Makes a menubutton widget with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. A click on the menubutton posts the menu of `-menu`, at the side of `-direction`. The menubutton shows its `-text`, the value of its `-textvariable`, or its `-image`.

        The menu is usually a child of the menubutton, such as `.file.menu` for the menubutton `.file`. The parent of PATHNAME must exist, and PATHNAME must not. A menubutton is a `Menubutton` in CSS and for the option database, and `ztk::class` gives it a style class for a stylesheet.

        The theme draws the border and the padding, so `-borderwidth`, `-padx`, and `-pady` default to 0, and a value of the script overrides the theme.
    }
    returns {PATHNAME.}
    difference {`-indicatoron`, `-highlightbackground`, and `-highlightcolor` are stored with no effect.}
    difference {The theme gives the border and the padding, so `-borderwidth`, `-padx`, and `-pady` default to 0. In Tk 8.6.16 the defaults are 1, `4p`, and `3p`.}
    difference {The size in a `-font` description can have a fraction, such as `{Helvetica 12.5}`. Tk 8.6.16 needs an integer.}
    see {button label {menubutton configure}}
    binding <Button-1> {A press gives the button the focus and posts its `-menu` next to it, on the side of `-direction`. A disabled button posts no menu.}
    binding <B1-Motion> {With button 1 down, the entry of the posted menu under the pointer becomes active.}
    binding <ButtonRelease-1> {The release over an entry of the menu invokes the entry. A release near the point of the press keeps the menu posted, so a click opens the menu and a second click picks an entry.}
    binding <Key-space> {Posts the menu and makes its first entry active, for the arrow keys.}
    binding <Key-Return> {The same as the space key.}
    example {
        menubutton .file -text File -menu .file.menu
        menu .file.menu
        .file.menu add command -label Open
        .file cget -menu
    } .file.menu
    example {winfo class [menubutton .go]} Menubutton
    error {menubutton .x -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        menubutton .twice
        menubutton .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {menubutton .no.b} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {menubutton} {wrong # args: should be "menubutton pathName ?-option value ...?"} {TCL WRONGARGS}
    option -activebackground {
        look {#fde68a #bfdbfe} -with {-text File -state active}
        value COLOR
        type color
        default {#ececec}
        dbname activeBackground
        dbclass Foreground
        summary {The background color of the active state, in the look of Tk on X11.}
        description {
            The background of the menubutton while the pointer is over it or its state is `active`. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            menubutton .activebackground -activebackground {#336699}
            .activebackground cget -activebackground
        } {#336699}
        error {menubutton .activebackground2 -activebackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -activeforeground {
        look {#b91c1c #2563eb} -with {-text File -state active}
        value COLOR
        type color
        default {#000000}
        dbname activeForeground
        dbclass Background
        summary {The text color of the active state, in the look of Tk on X11.}
        description {
            The color of the text while the pointer is over the menubutton or its state is `active`.
        }
        example {
            menubutton .activeforeground -activeforeground {#336699}
            .activeforeground cget -activeforeground
        } {#336699}
        error {menubutton .activeforeground2 -activeforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -anchor {
        look {w center e} -with {-text File -width 14}
        value ANCHOR
        type anchor
        default center
        dbname anchor
        dbclass Anchor
        summary {The place of the content in a menubutton larger than it.}
        description {
            When the menubutton is larger than its text or image, the anchor puts the content at that side or corner. `center` puts it in the middle.
        }
        values {n ne e se s sw w nw center}
        example {
            menubutton .anchor -anchor w
            .anchor cget -anchor
        } w
        error {menubutton .anchor2 -anchor middle} {bad anchor "middle": must be n, ne, e, se, s, sw, w, nw, or center} {TCL LOOKUP INDEX anchor middle}
    }
    option -background {
        look {#fde68a #bfdbfe} -with {-text File}
        value COLOR
        type color
        default {#d9d9d9}
        dbname background
        dbclass Background
        summary {The background color of the menubutton.}
        description {
            The color behind the content. `-bg` is the same option. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`. With no text color from the script, from `-foreground`, a rule, or the option database, ztk draws the text black or white when the color of the theme has less than 4.5 to 1 on this color; Tk keeps the foreground ([Differences from Tk](differences/)).
        }
        example {
            menubutton .background -background {#336699}
            .background cget -background
        } {#336699}
        error {menubutton .background2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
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
            menubutton .bitmap -bitmap error
            .bitmap cget -bitmap
        } error
        error {menubutton .bitmap2 -bitmap nobitmap} {bitmap "nobitmap" not defined} {TK LOOKUP BITMAP nobitmap}
    }
    option -borderwidth {
        look {0 1 4} -with {-text File -relief solid}
        value DISTANCE
        type {screen distance}
        default 0
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border of the menubutton.}
        description {
            The width of the border around the menubutton. `-bd` is the same option. The default 0 leaves the border to the theme, and a value of the script replaces it. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            menubutton .borderwidth -borderwidth 4
            .borderwidth cget -borderwidth
        } 4
        error {menubutton .borderwidth2 -borderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {menubutton .borderwidth2 -borderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default {}
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the menubutton.}
        description {
            A cursor name of Tk, such as `hand2` or `xterm`. A value that starts with `@` names a file. An empty value uses the cursor of the parent.
        }
        example {
            menubutton .cursor -cursor hand2
            .cursor cget -cursor
        } hand2
        error {menubutton .cursor2 -cursor nocursor} {bad cursor spec "nocursor"} {TK VALUE CURSOR}
    }
    option -direction {
        value WORD
        type direction
        default below
        dbname direction
        dbclass Direction
        summary {Where the menu opens, from the menubutton.}
        description {
            `below` opens the menu under the menubutton, `above` over it, and `left` and `right` at that side. `flush` puts the menu on the menubutton, with its first entry at the place of the menubutton.
        }
        values {above below flush left right}
        example {
            menubutton .direction -direction above
            .direction cget -direction
        } above
        error {menubutton .direction2 -direction bogus} {bad direction "bogus": must be above, below, flush, left, or right} {TCL LOOKUP INDEX direction bogus}
    }
    option -disabledforeground {
        look {#888888 #b91c1c} -with {-text File -state disabled}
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
            menubutton .disabledforeground -disabledforeground {#336699}
            .disabledforeground cget -disabledforeground
        } {#336699}
        error {menubutton .disabledforeground2 -disabledforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -font {
        look {TkDefaultFont TkFixedFont {Helvetica 16 bold}} -with {-text File}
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
            menubutton .font -font {Helvetica 12 bold}
            .font cget -font
        } {Helvetica 12 bold}
        error {menubutton .font2 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE INTEGER} -tcl 8.6
        error {menubutton .font2 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -foreground {
        look {#b91c1c #2563eb} -with {-text File}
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
            menubutton .foreground -foreground {#336699}
            .foreground cget -foreground
        } {#336699}
        error {menubutton .foreground2 -foreground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -height {
        value LINES
        type integer
        default 0
        dbname height
        dbclass Height
        summary {The height of the menubutton in lines of text, or in pixels for an image.}
        description {
            For a menubutton with text, the height in lines of the font. For a menubutton with an image, the height in pixels. 0 makes the menubutton as tall as its content.
        }
        example {
            menubutton .height -height 5
            .height cget -height
        } 5
        error {menubutton .height2 -height x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {menubutton .height2 -height x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -highlightbackground {
        value COLOR
        type color
        default {#d9d9d9}
        dbname highlightBackground
        dbclass HighlightBackground
        summary {The color of the focus ring while the menubutton has no focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the menubutton does not have the focus. ztk stores the value with no effect.
        }
        example {
            menubutton .highlightbackground -highlightbackground {#336699}
            .highlightbackground cget -highlightbackground
        } {#336699}
        error {menubutton .highlightbackground2 -highlightbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightcolor {
        value COLOR
        type color
        default {#000000}
        dbname highlightColor
        dbclass HighlightColor
        summary {The color of the focus ring while the menubutton has the focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the menubutton has the focus. ztk stores the value with no effect.
        }
        example {
            menubutton .highlightcolor -highlightcolor {#336699}
            .highlightcolor cget -highlightcolor
        } {#336699}
        error {menubutton .highlightcolor2 -highlightcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightthickness {
        value DISTANCE
        type {screen distance}
        default 0
        dbname highlightThickness
        dbclass HighlightThickness
        summary {The width of the focus ring, in the look of Tk on X11.}
        description {
            The width of the ring around the menubutton that shows the focus. The modern theme draws the focus with the stylesheet.
        }
        example {
            menubutton .highlightthickness -highlightthickness 4
            .highlightthickness cget -highlightthickness
        } 4
        error {menubutton .highlightthickness2 -highlightthickness x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {menubutton .highlightthickness2 -highlightthickness x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -image {
        look {{} ::ref::icon} -with {-text File -compound left} -note {`::ref::icon` is a photo image of 16 by 16 pixels.}
        value IMAGE
        type {image name}
        default {}
        dbname image
        dbclass Image
        summary {An image to show in place of the text.}
        description {
            The name of an image of `image create`. With an image and `-compound none`, the menubutton shows the image and no text.
        }
        example {
            image create photo pic -width 8 -height 8
            menubutton .image -image pic
            .image cget -image
        } pic
        error {menubutton .image2 -image noimage} {image "noimage" doesn't exist} {TK LOOKUP IMAGE noimage} -tcl 8.6
        error {menubutton .image2 -image noimage} {image "noimage" does not exist} {TK LOOKUP IMAGE noimage} -tcl 9.1
    }
    option -indicatoron {
        value BOOLEAN
        type boolean
        default 0
        dbname indicatorOn
        dbclass IndicatorOn
        summary {Whether the menubutton draws an indicator of its menu.}
        description {
            In Tk, a true value draws a small box at the right side of the menubutton, as in an option menu. ztk stores the value with no effect.
        }
        example {
            menubutton .indicatoron -indicatoron 1
            .indicatoron cget -indicatoron
        } 1
        error {menubutton .indicatoron2 -indicatoron maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -justify {
        look {left center right} -with {-text "Short\nA longer line"}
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
            menubutton .justify -justify left
            .justify cget -justify
        } left
        error {menubutton .justify2 -justify middle} {bad justification "middle": must be left, right, or center} {TCL LOOKUP INDEX justification middle}
    }
    option -menu {
        value MENU
        type {widget path name}
        default {}
        dbname menu
        dbclass Menu
        summary {The menu that the menubutton opens.}
        description {
            The path name of a `menu` widget. A click on the menubutton posts the menu at the place of `-direction`. In Tk the menu must be a child of the menubutton, so that the keyboard can move through it.
        }
        example {
            menubutton .menu -text File -menu .menu.items
            menu .menu.items
            .menu.items add command -label Open
            .menu cget -menu
        } .menu.items
        noerrors {ztk stores each value with no check, as Tk 8.6.16 does.}
    }
    option -padx {
        look {1 4 16} -with {-text File}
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
            menubutton .padx -padx 4
            .padx cget -padx
        } 4
        error {menubutton .padx2 -padx x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {menubutton .padx2 -padx x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -pady {
        look {1 2 10} -with {-text File}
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
            menubutton .pady -pady 4
            .pady cget -pady
        } 4
        error {menubutton .pady2 -pady x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {menubutton .pady2 -pady x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -relief {
        look {flat raised sunken groove ridge solid} -with {-text File -borderwidth 4} -note {The modern theme draws each relief but `flat` with the same border.}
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
            menubutton .relief -relief groove
            .relief cget -relief
        } groove
        error {menubutton .relief2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -compound {
        look {none center top bottom left right} -with {-text File -image ::ref::icon}
        value WORD
        type compound
        default none
        dbname compound
        dbclass Compound
        summary {Shows the image and the text together, with the image at that side.}
        description {
            With `none`, a menubutton with an `-image` shows only the image. Each other value shows the image and the text, with the image at that side of the text, or under the text with `center`.
        }
        values {bottom center left none right top}
        example {
            menubutton .compound -compound bottom
            .compound cget -compound
        } bottom
        error {menubutton .compound2 -compound bogus} {bad compound "bogus": must be bottom, center, left, none, right, or top} {TCL LOOKUP INDEX compound bogus}
    }
    option -state {
        look {normal active disabled} -with {-text File}
        value STATE
        type state
        default normal
        dbname state
        dbclass State
        summary {The state of the menubutton: normal, active, or disabled.}
        description {
            `disabled` draws the text with `-disabledforeground`, and a click does not open the menu. `active` uses the colors of `-activebackground` and `-activeforeground`.
        }
        values {active disabled normal}
        example {
            menubutton .state -state disabled
            .state cget -state
        } disabled
        error {menubutton .state2 -state busy} {bad state "busy": must be active, disabled, or normal} {TCL LOOKUP INDEX state busy}
    }
    option -takefocus {
        value TEXT
        type string
        default 0
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the menubutton.}
        description {
            `1` puts the menubutton in the order of the Tab key, and `0` leaves it out. An empty value uses the default rule of Tk for the widget. In Tk the value can also be a script, and its result is the answer. ztk stores each value with no check.
        }
        example {
            menubutton .takefocus -takefocus 1
            .takefocus cget -takefocus
        } 1
        noerrors {ztk stores each value of the option with no check.}
    }
    option -text {
        look {File {Recent files}}
        value TEXT
        type string
        default {}
        dbname text
        dbclass Text
        summary {The text of the menubutton.}
        description {
            The text that the menubutton shows. A newline starts a new line.
        }
        example {
            menubutton .text -text Save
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
        summary {A global variable whose value is the text of the menubutton.}
        description {
            The menubutton shows the value of the global variable VAR, and changes its text when the variable changes. The variable stays after the menubutton is destroyed.
        }
        example {
            menubutton .textvariable -textvariable v
            .textvariable cget -textvariable
        } v
        noerrors {Each name is a valid variable name.}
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
            menubutton .underline -underline 5
            .underline cget -underline
        } 5
        error {menubutton .underline2 -underline x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {menubutton .underline2 -underline x} {bad index "x": must be integer?[+-]integer?, end?[+-]integer?, or ""} NONE -tcl 9.1
    }
    option -width {
        look {0 8 14} -with {-text File}
        value CHARS
        type integer
        default 0
        dbname width
        dbclass Width
        summary {The width of the menubutton in characters of the font, or in pixels for an image.}
        description {
            For a menubutton with text, the width in average characters of the font. For a menubutton with an image, the width in pixels. 0 makes the menubutton as wide as its content.
        }
        example {
            menubutton .width -width 5
            .width cget -width
        } 5
        error {menubutton .width2 -width x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {menubutton .width2 -width x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -wraplength {
        look {0 60} -with {-text {A text that is long enough to wrap}}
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
            menubutton .wraplength -wraplength 4
            .wraplength cget -wraplength
        } 4
        error {menubutton .wraplength2 -wraplength x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {menubutton .wraplength2 -wraplength x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }

    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the menubutton.}
        description {
            Gives the value of OPTION, with its full name or a short form such as `-bg`.
        }
        returns {The value of the option.}
        see {{menubutton configure}}
        example {
            menubutton .cg -text File
            .cg cget -text
        } File
        error {menubutton .cg2; .cg2 cget -foo} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
        error {menubutton .cg3; .cg3 cget} {wrong # args: should be ".cg3 cget option"} {TCL WRONGARGS}
    }

    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the menubutton.}
        description {
            With no argument, gives a list with an entry for each option. With one OPTION, gives its entry: the option, its database name, its database class, the default, and the value. A short form such as `-bd` has the entry `{-bd -borderwidth}`.

            With pairs of options and values, sets each option in order and gives an empty string. A bad value stops at that option with an error.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{menubutton cget}}
        example {
            menubutton .cf -text File
            .cf configure -text
        } {-text text Text {} File}
        example {
            menubutton .cf2
            llength [.cf2 configure]
        } 33
        error {menubutton .cf3; .cf3 configure -relief flat -cursor} {value for "-cursor" missing} {TK VALUE_MISSING}
        error {menubutton .cf4; .cf4 configure -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    }
}
