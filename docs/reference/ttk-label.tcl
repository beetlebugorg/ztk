# The widget reference: ttk::label. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command ttk::label {
    area ttk
    kind widget
    since 1.0.0-beta.1
    synopsis {ttk::label PATHNAME ?OPTION VALUE ...?}
    summary {Makes a themed label: a widget that shows a text, an image, or both, and runs no script.}
    description {
        Makes a themed label with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. The label shows its `-text`, the value of its `-textvariable`, or its `-image`. It runs no command on a click: a script can bind one with `bind`.

        The parent of PATHNAME must exist, and PATHNAME must not. The class of the label is `TLabel`, the name of its style. In ztk the label uses the code and the CSS rules of the classic `label`, so one stylesheet styles both.

        A themed label has a few options for its look, such as `-background`, `-foreground`, and `-font`. An empty value of one of them uses the value of the style.
    }
    returns {PATHNAME.}
    difference {`-cursor` accepts each value with no check. Tk 8.6.16 gives an error for a cursor name that does not exist.}
    difference {The errors of `state`, `instate`, `identify`, and of an unknown widget command have the error code `NONE`. Tk 8.6.16 gives a code such as `TTK VALUE STATE` or `TCL LOOKUP INDEX`. The error of `-underline` has the code `TCL VALUE NUMBER`, where Tk 8.6.16 gives `TCL VALUE INTEGER`.}
    difference {The states `active` and `hover` are one flag, so `-state active` turns on both.}
    see {label ttk::button {ttk::label state} {ttk::label configure}}
    state disabled {The theme draws the text grayed.}
    look {{} disabled} -with {-text Name}
    example {
        ttk::label .name -text Name
        .name cget -text
    } Name
    example {winfo class [ttk::label .go -text Go]} TLabel
    error {ttk::label .nocmd -text Hi -command x} {unknown option "-command"} {TK LOOKUP OPTION -command} -note {A label has no command.}
    error {
        ttk::label .twice
        ttk::label .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {ttk::label .no.l} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {ttk::label} {wrong # args: should be "ttk::label pathName ?-option value ...?"} {TCL WRONGARGS}
    option -anchor {
        look {w center e} -with {-text Name -width 14 -relief solid -borderwidth 1}
        value ANCHOR
        type anchor
        default w
        dbname anchor
        dbclass Anchor
        summary {The place of the content in a label larger than it.}
        description {
            When the label is larger than its text or image, such as with `-width` or a geometry manager that stretches it, the anchor puts the content at that side or corner. `center` puts it in the middle.
        }
        values {n ne e se s sw w nw center}
        example {
            ttk::label .tlan -text Go -anchor e
            .tlan cget -anchor
        } e
        error {ttk::label .tlan2 -anchor middle} {bad anchor "middle": must be n, ne, e, se, s, sw, w, nw, or center} {TCL LOOKUP INDEX anchor middle} -tcl 8.6
        error {ttk::label .tlan2 -anchor middle} {bad anchor "middle": must be n, ne, e, se, s, sw, w, nw, center, or ""} {TCL LOOKUP INDEX anchor middle} -tcl 9.1
    }
    option -background {
        look {{} #fde68a #bfdbfe} -with {-text Name}
        value COLOR
        type color
        default {}
        dbname frameColor
        dbclass FrameColor
        summary {The background color of the label, in place of the color of the style.}
        description {
            The color behind the text. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`. An empty value uses the color of the style. With no text color from the script, from `-foreground`, a rule, or the option database, ztk draws the text black or white when the color of the theme has less than 4.5 to 1 on this color; Tk keeps the foreground ([Differences from Tk](differences/)).
        }
        example {
            ttk::label .tlbg -background red
            .tlbg cget -background
        } red
        error {ttk::label .tlbg2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -borderwidth {
        look {0 1 3} -with {-text Name -relief solid}
        value DISTANCE
        type {screen distance}
        default {}
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border, in place of the border of the style.}
        description {
            The width of the border around the label. An empty value uses the border of the style. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            ttk::label .tlbw -text Hi
            ttk::label .tlbw5 -text Hi -borderwidth 5
            expr {[winfo reqwidth .tlbw5] - [winfo reqwidth .tlbw]}
        } 10
        error {ttk::label .tlbw2 -borderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {ttk::label .tlbw2 -borderwidth x} {expected screen distance or "" but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -class {
        value CLASS
        type {class name}
        default {}
        summary {The class of the widget for the option database and for the bindings, set only at creation.}
        description {
            The class name replaces the class of the style, such as `TLabel`, in `winfo class` and in the bind tags of the widget. Give it in the call that makes the widget. A later `configure` of the option gives an error.
        }
        example {
            ttk::label .tlcl -class Fancy
            winfo class .tlcl
        } Fancy
        example {
            ttk::label .tlcl3
            winfo class .tlcl3
        } TLabel
        error {
            ttk::label .tlcl2
            .tlcl2 configure -class Other
        } {attempt to change read-only option} NONE
    }
    option -compound {
        look {none text image center top bottom left right} -with {-text Name -image ::ref::icon} -note {`none` shows the image when the widget has one, as `image` does, and as in Tk.}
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
            image create photo tlpic -width 40 -height 20
            ttk::label .tlcpi -image tlpic -text Save
            ttk::label .tlcpl -image tlpic -text Save -compound left
            expr {[winfo reqwidth .tlcpl] > [winfo reqwidth .tlcpi]}
        } 1
        error {ttk::label .tlco -compound sideways} {bad compound "sideways": must be none, text, image, center, top, bottom, left, or right} {TCL LOOKUP INDEX compound sideways} -tcl 8.6
        error {ttk::label .tlco -compound sideways} {bad compound "sideways": must be none, text, image, center, top, bottom, left, right, or ""} {TCL LOOKUP INDEX compound sideways} -tcl 9.1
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
            ttk::label .tlcu -cursor hand2
            .tlcu cget -cursor
        } hand2
    }
    option -font {
        look {TkDefaultFont TkFixedFont {Helvetica 16 bold}} -with {-text Name}
        value FONT
        type font
        default {}
        dbname font
        dbclass Font
        summary {The font of the text, in place of the font of the style.}
        description {
            A font name, such as `TkDefaultFont`, or a font description, such as `{Helvetica 12 bold}`. An empty value uses the font of the style. A larger font makes a larger label.
        }
        example {
            ttk::label .tlfo -text Hi
            ttk::label .tlfo2 -text Hi -font {Helvetica 24}
            expr {[winfo reqheight .tlfo2] > [winfo reqheight .tlfo]}
        } 1
        error {ttk::label .tlfo3 -font {Helvetica 12 weird}} {unknown font style "weird"} {TK LOOKUP FONT_STYLE weird}
    }
    option -foreground {
        look {{} #b91c1c #2563eb} -with {-text Name}
        value COLOR
        type color
        default {}
        dbname textColor
        dbclass TextColor
        summary {The color of the text, in place of the color of the style.}
        description {The color of the text. An empty value uses the color of the style.}
        example {
            ttk::label .tlfg -foreground #123456
            .tlfg cget -foreground
        } {#123456}
        error {ttk::label .tlfg2 -foreground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -image {
        look {{} ::ref::icon} -with {-text Name -compound left} -note {`::ref::icon` is a photo image of 16 by 16 pixels.}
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
            image create photo tlicon -width 40 -height 20
            ttk::label .tlim -image tlicon -text Save
            ttk::label .tlim2 -image tlicon
            expr {[winfo reqwidth .tlim] == [winfo reqwidth .tlim2]}
        } 1 -note {The text does not show, so the two widgets have the same width.}
        error {ttk::label .tlim3 -image noimage} {image "noimage" doesn't exist} {TK LOOKUP IMAGE noimage} -tcl 8.6
        error {ttk::label .tlim3 -image noimage} {image "noimage" does not exist} {TK LOOKUP IMAGE noimage} -tcl 9.1
    }
    option -justify {
        look {left center right} -with {-text "Short\nA longer line"}
        value SIDE
        type justification
        default left
        dbname justify
        dbclass Justify
        summary {The alignment of the lines of a text of more than one line.}
        description {
            How the lines of a text with more than one line line up with each other. A text breaks into lines at each newline and at `-wraplength`.
        }
        values {left center right}
        example {
            ttk::label .tlju -text "one\ntwo" -justify right
            .tlju cget -justify
        } right
        error {ttk::label .tlju2 -justify middle} {bad justification "middle": must be left, right, or center} {TCL LOOKUP INDEX justification middle} -tcl 8.6
        error {ttk::label .tlju2 -justify middle} {bad justification "middle": must be left, right, center, or ""} {TCL LOOKUP INDEX justification middle} -tcl 9.1
    }
    option -padding {
        look {{} 4 {16 4}} -with {-text Name -relief solid -borderwidth 1}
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
            ttk::label .tlpa -text Hi
            ttk::label .tlpa30 -text Hi -padding 30
            expr {[winfo reqwidth .tlpa30] > [winfo reqwidth .tlpa]}
        } 1
    }
    option -relief {
        look {flat raised sunken groove ridge solid} -with {-text Name -borderwidth 4 -padding 4}
        value RELIEF
        type relief
        default {}
        dbname relief
        dbclass Relief
        summary {The 3-D look of the border.}
        description {
            The style of the border: `raised` and `sunken` look 3-D, and `groove` and `ridge` are lines. The border shows only with a `-borderwidth` above 0. An empty value uses the relief of the style.
        }
        values {flat groove raised ridge solid sunken}
        example {
            ttk::label .tlre -text Go -relief sunken -borderwidth 2
            .tlre cget -relief
        } sunken
        error {ttk::label .tlre2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy} -tcl 8.6
        error {ttk::label .tlre2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, sunken, or ""} {TCL LOOKUP INDEX relief bumpy} -tcl 9.1
    }
    option -spans {
        value LIST
        type {span list}
        default {}
        dbname spans
        dbclass Spans
        summary {Parts of the text in the look of a CSS part, as the matched letters of a search.}
        description {
            LIST has groups of three words: START, END, and PART. The characters from index START up to END, not including END, take the color, the background, and the `text-decoration` of the CSS part PART of the label, as `Label::PART` or `.myclass::PART` in `ztk::style add`. LIST is a Tcl list. The indexes count code points from 0 across the lines, as `-underline` counts, and follow a wrap of `-wraplength`. A span starts and ends at the edges of whole grapheme clusters, and a span in text from right to left covers the places of its characters. The spans stay when the text changes. A span with an end at or before its start draws nothing, a span past the end of the text is cut at the end, a span stops before the ellipsis of `text-overflow: ellipsis`, and spans past the first 64 draw nothing. A part with no rule draws in the style of the label. A font in the rule has no effect, so the size of the label stays the same. A later span draws over an earlier one where they overlap. A line with a tab draws no span, and neither does a label with a `-textangle`. A disabled label keeps the colors of its spans: a rule as `Label::hit:disabled` gives them another look. Tk lacks this option: ztk adds it.
        }
        example {
            ztk::style add {Label::hit {color: #b91c1c; background: #fef08a}}
            ttk::label .tlsp -text "Find the match" -spans {9 14 hit}
            .tlsp cget -spans
        } {9 14 hit}
        error {ttk::label .tlsp2 -spans {0 4}} {bad span list "0 4": must be start end part ?start end part ...?} {TK VALUE SPANS}
    }
    option -state {
        look {normal disabled} -with {-text Name}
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
            ttk::label .tlst -state disabled
            .tlst instate disabled
        } 1
        example {
            ttk::label .tlst2
            .tlst2 state disabled
            .tlst2 cget -state
        } normal -note {The `state` command does not change the option.}
    }
    option -style {
        value STYLE
        type {style name}
        default {}
        dbname style
        dbclass Style
        summary {The style of the widget, such as `TLabel` or a style of the script such as `Accent.TLabel`.}
        description {
            An empty value uses the style `TLabel`. A style name of the script ends with the name of the base style, such as `Accent.TLabel`, and `ttk::style configure` and `ttk::style map` give it its options. A style with no settings looks like its base style.
        }
        noerrors {ztk stores each value of the option with no check, as Tk 8.6.16 does at creation.}
        example {
            ttk::style configure Accent.TLabel -foreground white
            ttk::label .tlsy -style Accent.TLabel
            .tlsy cget -style
        } Accent.TLabel
    }
    option -takefocus {
        value VALUE
        type {boolean, empty, or script}
        default {}
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the widget.}
        description {
            `1` puts the widget in the order of the Tab key, and `0` leaves it out. The default empty value uses the default rule of Tk, and this widget is not in the order of the Tab key with it. A script runs with the path of the widget appended, and its result is the answer.
        }
        noerrors {ztk stores each value of the option with no check.}
        example {
            ttk::label .tltf -takefocus 1
            .tltf cget -takefocus
        } 1
    }
    option -text {
        look {Name {Full name}}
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
            ttk::label .tltx -text Save
            set w [winfo reqwidth .tltx]
            .tltx configure -text "Save as"
            expr {[winfo reqwidth .tltx] > $w}
        } 1
    }
    option -textangle {
        value DEGREES
        type double
        default {}
        dbname textAngle
        dbclass Angle
        summary {The angle of the text in degrees.}
        description {
            The text turns counterclockwise by this angle about its center, and the requested size grows to hold the turned text. An empty value is 0. A label with an image does not turn. Tk 9.1 has this option, and ztk has it in each release.
        }
        example {
            ttk::label .tlta -text "Up the side" -textangle 90
            expr {[winfo reqheight .tlta] > [winfo reqwidth .tlta]}
        } 1
        error {ttk::label .tlta2 -textangle x} {expected floating-point number or "" but got "x"} {TCL VALUE NUMBER}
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
            set tltitle Open
            ttk::label .tltv -textvariable tltitle
            set w [winfo reqwidth .tltv]
            set tltitle "Open a file"
            expr {[winfo reqwidth .tltv] > $w}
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
            ttk::label .tlun -text Save -underline 0
            .tlun cget -underline
        } 0
        error {ttk::label .tlun2 -underline x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {ttk::label .tlun2 -underline x} {bad index "x": must be integer?[+-]integer?, end?[+-]integer?, or ""} NONE -tcl 9.1
    }
    option -width {
        look {{} 8 16} -with {-text Name -relief solid -borderwidth 1}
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
            ttk::label .tlwi -text Hi
            ttk::label .tlwi10 -text Hi -width 10
            expr {[winfo reqwidth .tlwi10] > [winfo reqwidth .tlwi]}
        } 1
    }
    option -wraplength {
        look {{} 60 120} -with {-text {A label with a long text that wraps}}
        value DISTANCE
        type {screen distance}
        default {}
        dbname wrapLength
        dbclass WrapLength
        summary {The longest line of the text before it breaks into a new line.}
        description {
            A text longer than this distance breaks at a space into more lines. A word that is wider than the distance breaks after a hyphen of it, or at a zero-width space (U+200B), and else at a letter. An empty value or 0 breaks no line, so the text is one line long unless it has newlines.
        }
        example {
            ttk::label .tlwr -text "one two three four five six"
            ttk::label .tlwr60 -text "one two three four five six" -wraplength 60
            expr {[winfo reqheight .tlwr60] > [winfo reqheight .tlwr] && [winfo reqwidth .tlwr60] < [winfo reqwidth .tlwr]}
        } 1
        error {ttk::label .tlwr2 -wraplength x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {ttk::label .tlwr2 -wraplength x} {expected screen distance or "" but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    subcommand state {
        synopsis {PATHNAME state ?STATESPEC?}
        summary {Gives the state flags of the widget, or turns flags on and off.}
        description {
            With no argument, gives the list of the flags that are on. The flags are `active`, `disabled`, `focus`, `pressed`, `selected`, `background`, `alternate`, `invalid`, `readonly`, `hover`, and the user flags `user1` to `user6`.

            STATESPEC is a list of flags. A flag turns on, and a flag with a `!` before it turns off. The result is a spec that undoes the change: the flags that changed, each with the opposite form. A script can give that result to `state` to restore the old flags.
        }
        returns {The flags that are on, or a spec that undoes the change.}
        see {{ttk::label instate}}
        example {
            ttk::label .tlsx
            .tlsx state {disabled}
        } !disabled
        example {
            ttk::label .tlsx2
            .tlsx2 state {disabled invalid}
            .tlsx2 state
        } {disabled invalid}
        example {
            ttk::label .tlsx3
            set undo [.tlsx3 state readonly]
            .tlsx3 state $undo
            .tlsx3 instate readonly
        } 0
        error {ttk::label .tlsx4; .tlsx4 state bogus} {Invalid state name bogus} {TTK VALUE STATE}
        error {ttk::label .tlsx5; .tlsx5 state a b} {wrong # args: should be ".tlsx5 state state-spec"} {TCL WRONGARGS}
    }
    subcommand instate {
        synopsis {PATHNAME instate STATESPEC ?SCRIPT?}
        summary {Tests the state flags of the widget, and runs a script when they match.}
        description {
            STATESPEC is a list of flags, each with an optional `!` before it. The spec matches when each plain flag is on and each flag with `!` is off. With no SCRIPT, gives 1 for a match and 0 for no match. With SCRIPT, runs it at the global level on a match and gives its result, else gives an empty string.
        }
        returns {1 or 0, or the result of SCRIPT.}
        see {{ttk::label state}}
        example {
            ttk::label .tlis
            .tlis state disabled
            list [.tlis instate disabled] [.tlis instate !disabled]
        } {1 0}
        example {
            ttk::label .tlis2
            .tlis2 instate !disabled {list ok}
        } ok
        error {ttk::label .tlis3; .tlis3 instate} {wrong # args: should be ".tlis3 instate state-spec ?script?"} {TCL WRONGARGS}
        error {ttk::label .tlis4; .tlis4 instate bogus} {Invalid state name bogus} {TTK VALUE STATE}
    }
    subcommand identify {
        synopsis {PATHNAME identify ?element? X Y}
        summary {Gives the name of the element of the widget at a point.}
        description {
            X and Y are pixels from the top left corner of the widget. The result is the name of the element at that point, such as `label`. A point outside the widget, or a widget that is not on the screen, gives an empty string. The word `element` before X and Y gives the same result.
        }
        returns {The name of an element, or an empty string.}
        see {{ttk::label state}}
        example {
            ttk::label .tlid
            .tlid identify 5 5
        } {} -note {The widget is not on the screen yet.}
        error {ttk::label .tlid2; .tlid2 identify foo 1 1} {bad option "foo": must be element} NONE
        error {ttk::label .tlid3; .tlid3 identify 1} {wrong # args: should be ".tlid3 identify ?what? x y"} {TCL WRONGARGS}
    }
    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the widget.}
        description {
            Gives the value of OPTION. With no value from the script, the value is the default of the option. The option needs its full name.
        }
        returns {The value of the option.}
        see {{ttk::label configure}}
        example {
            ttk::label .tlcg -cursor hand2
            .tlcg cget -cursor
        } hand2
        error {ttk::label .tlcg3; .tlcg3 cget -bogus} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
        error {ttk::label .tlcg4; .tlcg4 cget} {wrong # args: should be ".tlcg4 cget option"} {TCL WRONGARGS}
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
        see {{ttk::label cget}}
        example {
            ttk::label .tlcf -cursor hand2
            .tlcf configure -cursor
        } {-cursor cursor Cursor {} hand2}
        example {
            ttk::label .tlcf3
            llength [.tlcf3 configure]
        } 20 -tcl 8.6
        example {
            ttk::label .tlcf3
            llength [.tlcf3 configure]
        } 21 -tcl 9.1
        error {ttk::label .tlcf4; .tlcf4 configure -cursor hand2 -style} {value for "-style" missing} {TK VALUE_MISSING}
        error {ttk::label .tlcf5; .tlcf5 configure -bogus 1} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
    }
}
