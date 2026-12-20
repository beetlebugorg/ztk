# The widget reference: ttk::button. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command ttk::button {
    area ttk
    kind widget
    since 1.0.0-beta.1
    synopsis {ttk::button PATHNAME ?OPTION VALUE ...?}
    summary {Makes a themed push button: a widget with a text or an image that runs a script when the user clicks it.}
    description {
        Makes a themed button with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. A click on the button runs the script of `-command`. The button shows its `-text`, the value of its `-textvariable`, or its `-image`.

        The parent of PATHNAME must exist, and PATHNAME must not. The class of the button is `TButton`, the name of its style. In ztk the button uses the code and the CSS rules of the classic `button`, so one stylesheet styles both. `ttk::style` changes the look of a style, and `-style` picks the style of one button.

        The button has state flags in place of the colors of a classic button. `state` turns a flag on or off, and `instate` tests the flags. A button with the flag `disabled` runs no script.
    }
    returns {PATHNAME.}
    difference {`-cursor` accepts each value with no check. Tk 8.6.16 gives an error for a cursor name that does not exist.}
    difference {The errors of `state`, `instate`, `identify`, and of an unknown widget command have the error code `NONE`. Tk 8.6.16 gives a code such as `TTK VALUE STATE` or `TCL LOOKUP INDEX`. The error of `-underline` has the code `TCL VALUE NUMBER`, where Tk 8.6.16 gives `TCL VALUE INTEGER`.}
    difference {The states `active` and `hover` are one flag, so `state active` turns on both.}
    difference {The theme of ztk gives a button no minimum width, so a button with a short text is narrower than in Tk 8.6.16.}
    see {button label {ttk::button invoke} {ttk::button state}}
    binding <Enter> {The pointer is over the button: the theme draws the hover look. A button that a press armed, and that the pointer left, arms again.}
    binding <Leave> {The pointer leaves the button: a release then runs no script.}
    binding <Button-1> {A press arms the button and gives it the focus. A press on a disabled button does not arm it or give it the focus.}
    binding <ButtonRelease-1> {The release runs the `-command` script, when the press armed the button and the pointer is still over it.}
    binding <Key-space> {Runs the `-command` script at once, as `invoke` does.}
    event <<Invoke>> {Runs the `-command` script at once, as the space key does. `event generate .b <<Invoke>>` sends it.}
    state active {The pointer is over the button. `hover` is the same flag in ztk.}
    state pressed {The button is pressed.}
    state focus {The button has the keyboard focus.}
    state disabled {The button runs no script, and the theme draws it grayed.}
    look {{} active pressed focus disabled} -with {-text Save}
    example {
        ttk::button .save -text Save -command {set ::saved 1}
        .save invoke
        set saved
    } 1
    example {winfo class [ttk::button .go -text Go]} TButton
    error {ttk::button .x -background red} {unknown option "-background"} {TK LOOKUP OPTION -background} -note {A themed button has no color options. A style gives the colors.}
    error {
        ttk::button .twice
        ttk::button .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {ttk::button .no.b} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {ttk::button} {wrong # args: should be "ttk::button pathName ?-option value ...?"} {TCL WRONGARGS}
    option -class {
        value CLASS
        type {class name}
        default {}
        summary {The class of the widget for the option database and for the bindings, set only at creation.}
        description {
            The class name replaces the class of the style, such as `TButton`, in `winfo class` and in the bind tags of the widget. Give it in the call that makes the widget. A later `configure` of the option gives an error.
        }
        example {
            ttk::button .tbcl -class Fancy
            winfo class .tbcl
        } Fancy
        example {
            ttk::button .tbcl3
            winfo class .tbcl3
        } TButton
        error {
            ttk::button .tbcl2
            .tbcl2 configure -class Other
        } {attempt to change read-only option} NONE
    }
    option -command {
        value SCRIPT
        type script
        default {}
        dbname command
        dbclass Command
        summary {The script that a click or `invoke` runs.}
        description {
            The script runs at the global level when the user clicks the button, and when a script calls `invoke`. Its result is the result of `invoke`, and an error of the script is the error of `invoke`. A button with the state flag `disabled` runs no script.
        }
        example {
            set n 0
            ttk::button .tbcm -command {incr ::n}
            .tbcm invoke
            .tbcm invoke
            set n
        } 2
        error {
            ttk::button .tbcm2 -command {error boom}
            .tbcm2 invoke
        } boom NONE
    }
    option -compound {
        look {none text image center top bottom left right} -with {-text Save -image ::ref::icon} -note {`none` shows the image when the widget has one, as `image` does, and as in Tk.}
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
            image create photo tbpic -width 40 -height 20
            ttk::button .tbcpi -image tbpic -text Save
            ttk::button .tbcpl -image tbpic -text Save -compound left
            expr {[winfo reqwidth .tbcpl] > [winfo reqwidth .tbcpi]}
        } 1
        error {ttk::button .tbco -compound sideways} {bad compound "sideways": must be none, text, image, center, top, bottom, left, or right} {TCL LOOKUP INDEX compound sideways} -tcl 8.6
        error {ttk::button .tbco -compound sideways} {bad compound "sideways": must be none, text, image, center, top, bottom, left, right, or ""} {TCL LOOKUP INDEX compound sideways} -tcl 9.1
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
            ttk::button .tbcu -cursor hand2
            .tbcu cget -cursor
        } hand2
    }
    option -default {
        value STATE
        type state
        default normal
        dbname default
        dbclass Default
        summary {Marks the default button of a dialog.}
        description {
            `active` marks the button as the default of its dialog, the one that the Return key of the dialog runs. `normal` is a button that can be the default, and `disabled` is a button that never is. The script binds the Return key itself. The value has no effect on the size of the button.
        }
        values {normal active disabled}
        example {
            ttk::button .tbde -text OK
            ttk::button .tbde2 -text OK -default active
            expr {[winfo reqwidth .tbde] == [winfo reqwidth .tbde2]}
        } 1
        error {ttk::button .tbde3 -default maybe} {bad default "maybe": must be normal, active, or disabled} {TCL LOOKUP INDEX default maybe} -tcl 8.6
        error {ttk::button .tbde3 -default maybe} {bad default "maybe": must be active, disabled, or normal} {TCL LOOKUP INDEX default maybe} -tcl 9.1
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
    option -image {
        look {{} ::ref::icon} -with {-text Save -compound left} -note {`::ref::icon` is a photo image of 16 by 16 pixels.}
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
            image create photo tbicon -width 40 -height 20
            ttk::button .tbim -image tbicon -text Save
            ttk::button .tbim2 -image tbicon
            expr {[winfo reqwidth .tbim] == [winfo reqwidth .tbim2]}
        } 1 -note {The text does not show, so the two widgets have the same width.}
        error {ttk::button .tbim3 -image noimage} {image "noimage" doesn't exist} {TK LOOKUP IMAGE noimage} -tcl 8.6
        error {ttk::button .tbim3 -image noimage} {image "noimage" does not exist} {TK LOOKUP IMAGE noimage} -tcl 9.1
    }
    option -padding {
        look {{} 2 {16 4} {24 12}} -with {-text Save}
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
            ttk::button .tbpa -text Hi
            ttk::button .tbpa30 -text Hi -padding 30
            expr {[winfo reqwidth .tbpa30] > [winfo reqwidth .tbpa]}
        } 1
    }
    option -state {
        look {normal disabled} -with {-text Save}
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
            ttk::button .tbst -state disabled
            .tbst instate disabled
        } 1
        example {
            ttk::button .tbst2
            .tbst2 state disabled
            .tbst2 cget -state
        } normal -note {The `state` command does not change the option.}
    }
    option -style {
        look {TButton Primary.TButton Danger.TButton} -with {-text Save}
        value STYLE
        type {style name}
        default {}
        dbname style
        dbclass Style
        summary {The style of the widget, such as `TButton` or a style of the script such as `Accent.TButton`.}
        description {
            An empty value uses the style `TButton`. A style name of the script ends with the name of the base style, such as `Accent.TButton`, and `ttk::style configure` and `ttk::style map` give it its options. A style with no settings looks like its base style.
        }
        noerrors {ztk stores each value of the option with no check, as Tk 8.6.16 does at creation.}
        example {
            ttk::style configure Accent.TButton -foreground white
            ttk::button .tbsy -style Accent.TButton
            .tbsy cget -style
        } Accent.TButton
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
            ttk::button .tbtf -takefocus 0
            .tbtf cget -takefocus
        } 0
    }
    option -text {
        look {Save {Save all files}}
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
            ttk::button .tbtx -text Save
            set w [winfo reqwidth .tbtx]
            .tbtx configure -text "Save as"
            expr {[winfo reqwidth .tbtx] > $w}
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
            set tbtitle Open
            ttk::button .tbtv -textvariable tbtitle
            set w [winfo reqwidth .tbtv]
            set tbtitle "Open a file"
            expr {[winfo reqwidth .tbtv] > $w}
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
            ttk::button .tbun -text Save -underline 0
            .tbun cget -underline
        } 0
        error {ttk::button .tbun2 -underline x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {ttk::button .tbun2 -underline x} {bad index "x": must be integer?[+-]integer?, end?[+-]integer?, or ""} NONE -tcl 9.1
    }
    option -width {
        look {{} 4 12} -with {-text Save}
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
            ttk::button .tbwi -text Hi
            ttk::button .tbwi10 -text Hi -width 10
            expr {[winfo reqwidth .tbwi10] > [winfo reqwidth .tbwi]}
        } 1
    }

    subcommand invoke {
        synopsis {PATHNAME invoke}
        summary {Runs the command of the button, as a click does.}
        description {
            Runs the `-command` script of the button at the global level and gives its result. A button with the state flag `disabled` runs no script and gives an empty string. An error of the script is the error of `invoke`. The command runs also with no window on the screen, so a test can drive a button with `invoke`.
        }
        returns {The result of the `-command` script, or an empty string.}
        see {{ttk::button configure}}
        example {
            ttk::button .tbiv -command {list a b}
            .tbiv invoke
        } {a b}
        example {
            ttk::button .tbiv2 -command {list a b}
            .tbiv2 state disabled
            .tbiv2 invoke
        } {}
        error {ttk::button .tbiv3; .tbiv3 invoke x} {wrong # args: should be ".tbiv3 invoke"} {TCL WRONGARGS}
    }
    subcommand state {
        synopsis {PATHNAME state ?STATESPEC?}
        summary {Gives the state flags of the widget, or turns flags on and off.}
        description {
            With no argument, gives the list of the flags that are on. The flags are `active`, `disabled`, `focus`, `pressed`, `selected`, `background`, `alternate`, `invalid`, `readonly`, `hover`, and the user flags `user1` to `user6`.

            STATESPEC is a list of flags. A flag turns on, and a flag with a `!` before it turns off. The result is a spec that undoes the change: the flags that changed, each with the opposite form. A script can give that result to `state` to restore the old flags.
        }
        returns {The flags that are on, or a spec that undoes the change.}
        see {{ttk::button instate}}
        example {
            ttk::button .tbsx
            .tbsx state {disabled}
        } !disabled
        example {
            ttk::button .tbsx2
            .tbsx2 state {disabled invalid}
            .tbsx2 state
        } {disabled invalid}
        example {
            ttk::button .tbsx3
            set undo [.tbsx3 state readonly]
            .tbsx3 state $undo
            .tbsx3 instate readonly
        } 0
        error {ttk::button .tbsx4; .tbsx4 state bogus} {Invalid state name bogus} {TTK VALUE STATE}
        error {ttk::button .tbsx5; .tbsx5 state a b} {wrong # args: should be ".tbsx5 state state-spec"} {TCL WRONGARGS}
    }
    subcommand instate {
        synopsis {PATHNAME instate STATESPEC ?SCRIPT?}
        summary {Tests the state flags of the widget, and runs a script when they match.}
        description {
            STATESPEC is a list of flags, each with an optional `!` before it. The spec matches when each plain flag is on and each flag with `!` is off. With no SCRIPT, gives 1 for a match and 0 for no match. With SCRIPT, runs it at the global level on a match and gives its result, else gives an empty string.
        }
        returns {1 or 0, or the result of SCRIPT.}
        see {{ttk::button state}}
        example {
            ttk::button .tbis
            .tbis state disabled
            list [.tbis instate disabled] [.tbis instate !disabled]
        } {1 0}
        example {
            ttk::button .tbis2
            .tbis2 instate !disabled {list ok}
        } ok
        error {ttk::button .tbis3; .tbis3 instate} {wrong # args: should be ".tbis3 instate state-spec ?script?"} {TCL WRONGARGS}
        error {ttk::button .tbis4; .tbis4 instate bogus} {Invalid state name bogus} {TTK VALUE STATE}
    }
    subcommand identify {
        synopsis {PATHNAME identify ?element? X Y}
        summary {Gives the name of the element of the widget at a point.}
        description {
            X and Y are pixels from the top left corner of the widget. The result is the name of the element at that point, such as `label`. A point outside the widget, or a widget that is not on the screen, gives an empty string. The word `element` before X and Y gives the same result.
        }
        returns {The name of an element, or an empty string.}
        see {{ttk::button state}}
        example {
            ttk::button .tbid
            .tbid identify 5 5
        } {} -note {The widget is not on the screen yet.}
        error {ttk::button .tbid2; .tbid2 identify foo 1 1} {bad option "foo": must be element} NONE
        error {ttk::button .tbid3; .tbid3 identify 1} {wrong # args: should be ".tbid3 identify ?what? x y"} {TCL WRONGARGS}
    }
    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the widget.}
        description {
            Gives the value of OPTION. With no value from the script, the value is the default of the option. The option needs its full name.
        }
        returns {The value of the option.}
        see {{ttk::button configure}}
        example {
            ttk::button .tbcg -cursor hand2
            .tbcg cget -cursor
        } hand2
        error {ttk::button .tbcg3; .tbcg3 cget -bogus} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
        error {ttk::button .tbcg4; .tbcg4 cget} {wrong # args: should be ".tbcg4 cget option"} {TCL WRONGARGS}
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
        see {{ttk::button cget}}
        example {
            ttk::button .tbcf -cursor hand2
            .tbcf configure -cursor
        } {-cursor cursor Cursor {} hand2}
        example {
            ttk::button .tbcf3
            llength [.tbcf3 configure]
        } 14 -tcl 8.6
        example {
            ttk::button .tbcf6
            llength [.tbcf6 configure]
        } 15 -tcl 9.1
        error {ttk::button .tbcf4; .tbcf4 configure -cursor hand2 -style} {value for "-style" missing} {TK VALUE_MISSING}
        error {ttk::button .tbcf5; .tbcf5 configure -bogus 1} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
    }
}
