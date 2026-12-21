# The widget reference: ttk::menubutton. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command ttk::menubutton {
    area ttk
    kind widget
    since 1.0.0-beta.1
    synopsis {ttk::menubutton PATHNAME ?OPTION VALUE ...?}
    summary {Makes a themed menubutton: a button that opens a menu.}
    description {
        Makes a themed menubutton with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. A click on the button, or the Space or Return key, posts the menu of `-menu` at the side of `-direction`. The menu runs the commands of its entries.

        Make the menu a child of the menubutton, such as `.file.menu` for the menubutton `.file`. The parent of PATHNAME must exist, and PATHNAME must not. The class of the menubutton is `TMenubutton`, the name of its style.
    }
    returns {PATHNAME.}
    difference {`-cursor` accepts each value with no check. Tk 8.6.16 gives an error for a cursor name that does not exist.}
    difference {The errors of `state`, `instate`, `identify`, and of an unknown widget command have the error code `NONE`. Tk 8.6.16 gives a code such as `TTK VALUE STATE` or `TCL LOOKUP INDEX`. The error of `-underline` has the code `TCL VALUE NUMBER`, where Tk 8.6.16 gives `TCL VALUE INTEGER`.}
    difference {The states `active` and `hover` are one flag, so `state active` turns on both.}
    difference {The error of a bad `-direction` lists the values in the order `above, below, flush, left, or right`. Tk 8.6.16 gives `above, below, left, right, or flush`.}
    see {ttk::button ttk::combobox {ttk::menubutton configure}}
    binding <Button-1> {A press gives the button the focus and posts its `-menu` next to it, on the side of `-direction`. A disabled button posts no menu.}
    binding <B1-Motion> {With button 1 down, the entry of the posted menu under the pointer becomes active.}
    binding <ButtonRelease-1> {The release over an entry of the menu invokes the entry. A release near the point of the press keeps the menu posted, so a click opens the menu and a second click picks an entry.}
    binding <Key-space> {Posts the menu and makes its first entry active, for the arrow keys.}
    binding <Key-Return> {The same as the space key.}
    state active {The pointer is over the button. `hover` is the same flag in ztk.}
    state focus {The button has the keyboard focus.}
    state disabled {The button posts no menu, and the theme draws it grayed.}
    look {{} active focus disabled} -with {-text File}
    example {
        ttk::menubutton .file -text File -menu .file.menu
        menu .file.menu -postcommand {set ::posted 1}
        .file.menu add command -label Open
        pack .file
        update
        event generate .file <Button-1> -x 5 -y 5
        update
        set ::posted
    } 1
    example {winfo class [ttk::menubutton .edit -text Edit]} TMenubutton
    error {ttk::menubutton .x -command {puts hi}} {unknown option "-command"} {TK LOOKUP OPTION -command} -note {A menubutton has no command. The entries of its menu have the commands.}
    error {
        ttk::menubutton .twice
        ttk::menubutton .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {ttk::menubutton .no.m} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {ttk::menubutton} {wrong # args: should be "ttk::menubutton pathName ?-option value ...?"} {TCL WRONGARGS}
    option -class {
        value CLASS
        type {class name}
        default {}
        summary {The class of the widget for the option database and for the bindings, set only at creation.}
        description {
            The class name replaces the class of the style, such as `TMenubutton`, in `winfo class` and in the bind tags of the widget. Give it in the call that makes the widget. A later `configure` of the option gives an error.
        }
        example {
            ttk::menubutton .tmbcl -class Fancy
            winfo class .tmbcl
        } Fancy
        example {
            ttk::menubutton .tmbcl3
            winfo class .tmbcl3
        } TMenubutton
        error {
            ttk::menubutton .tmbcl2
            .tmbcl2 configure -class Other
        } {attempt to change read-only option} NONE
    }
    option -compound {
        look {none text image center top bottom left right} -with {-text File -image ::ref::icon} -note {`none` shows the image when the widget has one, as `image` does, and as in Tk.}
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
            image create photo tmbpic -width 40 -height 20
            ttk::menubutton .tmbcpi -image tmbpic -text Save
            ttk::menubutton .tmbcpl -image tmbpic -text Save -compound left
            expr {[winfo reqwidth .tmbcpl] > [winfo reqwidth .tmbcpi]}
        } 1
        error {ttk::menubutton .tmbco -compound sideways} {bad compound "sideways": must be none, text, image, center, top, bottom, left, or right} {TCL LOOKUP INDEX compound sideways} -tcl 8.6
        error {ttk::menubutton .tmbco -compound sideways} {bad compound "sideways": must be none, text, image, center, top, bottom, left, right, or ""} {TCL LOOKUP INDEX compound sideways} -tcl 9.1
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
            ttk::menubutton .tmbcu -cursor hand2
            .tmbcu cget -cursor
        } hand2
    }
    option -direction {
        value DIRECTION
        type direction
        default below
        dbname direction
        dbclass Direction
        summary {The side of the button where the menu opens.}
        description {The menu opens at that side of the button when the user clicks it.}
        choice above {The menu opens above the button.}
        choice below {The menu opens below the button.}
        choice left {The menu opens at the left of the button.}
        choice right {The menu opens at the right of the button.}
        choice flush {The menu opens over the button, with its corner at the corner of the button.}
        example {
            ttk::menubutton .tmbdi -direction above
            .tmbdi cget -direction
        } above
        error {ttk::menubutton .tmbdi2 -direction bogus} {bad direction "bogus": must be above, below, left, right, or flush} {TCL LOOKUP INDEX direction bogus} -tcl 8.6
        error {ttk::menubutton .tmbdi2 -direction bogus} {bad direction "bogus": must be above, below, flush, left, or right} {TCL LOOKUP INDEX direction bogus} -tcl 9.1
    }
    option -image {
        look {{} ::ref::icon} -with {-text File -compound left}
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
            image create photo tmbicon -width 40 -height 20
            ttk::menubutton .tmbim -image tmbicon -text Save
            ttk::menubutton .tmbim2 -image tmbicon
            expr {[winfo reqwidth .tmbim] == [winfo reqwidth .tmbim2]}
        } 1 -note {The text does not show, so the two widgets have the same width.}
        error {ttk::menubutton .tmbim3 -image noimage} {image "noimage" doesn't exist} {TK LOOKUP IMAGE noimage} -tcl 8.6
        error {ttk::menubutton .tmbim3 -image noimage} {image "noimage" does not exist} {TK LOOKUP IMAGE noimage} -tcl 9.1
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

    option -menu {
        value MENU
        type {widget path}
        default {}
        dbname menu
        dbclass Menu
        summary {The path of the menu that the button opens.}
        description {
            The menu must be a child of the menubutton. The menu does not need to exist when the option is set, but it must exist when the user clicks the button.
        }
        noerrors {ztk stores each value of the option with no check, as Tk 8.6.16 does.}
        example {
            ttk::menubutton .tmbme -text View -menu .tmbme.m
            .tmbme cget -menu
        } .tmbme.m
    }
    option -padding {
        look {{} 2 {16 4}} -with {-text File}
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
            ttk::menubutton .tmbpa -text Hi
            ttk::menubutton .tmbpa30 -text Hi -padding 30
            expr {[winfo reqwidth .tmbpa30] > [winfo reqwidth .tmbpa]}
        } 1
    }
    option -state {
        look {normal disabled} -with {-text File}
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
            ttk::menubutton .tmbst -state disabled
            .tmbst instate disabled
        } 1
        example {
            ttk::menubutton .tmbst2
            .tmbst2 state disabled
            .tmbst2 cget -state
        } normal -note {The `state` command does not change the option.}
    }
    option -style {
        value STYLE
        type {style name}
        default {}
        dbname style
        dbclass Style
        summary {The style of the widget, such as `TMenubutton` or a style of the script such as `Accent.TMenubutton`.}
        description {
            An empty value uses the style `TMenubutton`. A style name of the script ends with the name of the base style, such as `Accent.TMenubutton`, and `ttk::style configure` and `ttk::style map` give it its options. A style with no settings looks like its base style.
        }
        noerrors {ztk stores each value of the option with no check, as Tk 8.6.16 does at creation.}
        example {
            ttk::style configure Accent.TMenubutton -foreground white
            ttk::menubutton .tmbsy -style Accent.TMenubutton
            .tmbsy cget -style
        } Accent.TMenubutton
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
            ttk::menubutton .tmbtf -takefocus 0
            .tmbtf cget -takefocus
        } 0
    }
    option -text {
        look {File {Recent files}}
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
            ttk::menubutton .tmbtx -text Save
            set w [winfo reqwidth .tmbtx]
            .tmbtx configure -text "Save as"
            expr {[winfo reqwidth .tmbtx] > $w}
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
            set tmbtitle Open
            ttk::menubutton .tmbtv -textvariable tmbtitle
            set w [winfo reqwidth .tmbtv]
            set tmbtitle "Open a file"
            expr {[winfo reqwidth .tmbtv] > $w}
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
            ttk::menubutton .tmbun -text Save -underline 0
            .tmbun cget -underline
        } 0
        error {ttk::menubutton .tmbun2 -underline x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {ttk::menubutton .tmbun2 -underline x} {bad index "x": must be integer?[+-]integer?, end?[+-]integer?, or ""} NONE -tcl 9.1
    }
    option -width {
        look {{} 4 14} -with {-text File}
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
            ttk::menubutton .tmbwi -text Hi
            ttk::menubutton .tmbwi10 -text Hi -width 10
            expr {[winfo reqwidth .tmbwi10] > [winfo reqwidth .tmbwi]}
        } 1
    }
    subcommand state {
        synopsis {PATHNAME state ?STATESPEC?}
        summary {Gives the state flags of the widget, or turns flags on and off.}
        description {
            With no argument, gives the list of the flags that are on. The flags are `active`, `disabled`, `focus`, `pressed`, `selected`, `background`, `alternate`, `invalid`, `readonly`, `hover`, and the user flags `user1` to `user6`.

            STATESPEC is a list of flags. A flag turns on, and a flag with a `!` before it turns off. The result is a spec that undoes the change: the flags that changed, each with the opposite form. A script can give that result to `state` to restore the old flags.
        }
        returns {The flags that are on, or a spec that undoes the change.}
        see {{ttk::menubutton instate}}
        example {
            ttk::menubutton .tmbsx
            .tmbsx state {disabled}
        } !disabled
        example {
            ttk::menubutton .tmbsx2
            .tmbsx2 state {disabled invalid}
            .tmbsx2 instate {disabled invalid}
        } 1
        example {
            ttk::menubutton .tmbsx3
            set undo [.tmbsx3 state readonly]
            .tmbsx3 state $undo
            .tmbsx3 instate readonly
        } 0
        error {ttk::menubutton .tmbsx4; .tmbsx4 state bogus} {Invalid state name bogus} {TTK VALUE STATE}
        error {ttk::menubutton .tmbsx5; .tmbsx5 state a b} {wrong # args: should be ".tmbsx5 state state-spec"} {TCL WRONGARGS}
    }
    subcommand instate {
        synopsis {PATHNAME instate STATESPEC ?SCRIPT?}
        summary {Tests the state flags of the widget, and runs a script when they match.}
        description {
            STATESPEC is a list of flags, each with an optional `!` before it. The spec matches when each plain flag is on and each flag with `!` is off. With no SCRIPT, gives 1 for a match and 0 for no match. With SCRIPT, runs it at the global level on a match and gives its result, else gives an empty string.
        }
        returns {1 or 0, or the result of SCRIPT.}
        see {{ttk::menubutton state}}
        example {
            ttk::menubutton .tmbis
            .tmbis state disabled
            list [.tmbis instate disabled] [.tmbis instate !disabled]
        } {1 0}
        example {
            ttk::menubutton .tmbis2
            .tmbis2 instate !disabled {list ok}
        } ok
        error {ttk::menubutton .tmbis3; .tmbis3 instate} {wrong # args: should be ".tmbis3 instate state-spec ?script?"} {TCL WRONGARGS}
        error {ttk::menubutton .tmbis4; .tmbis4 instate bogus} {Invalid state name bogus} {TTK VALUE STATE}
    }
    subcommand identify {
        synopsis {PATHNAME identify ?element? X Y}
        summary {Gives the name of the element of the widget at a point.}
        description {
            X and Y are pixels from the top left corner of the widget. The result is the name of the element at that point, such as `label`. A point outside the widget, or a widget that is not on the screen, gives an empty string. The word `element` before X and Y gives the same result.
        }
        returns {The name of an element, or an empty string.}
        see {{ttk::menubutton state}}
        example {
            ttk::menubutton .tmbid
            .tmbid identify 5 5
        } {} -note {The widget is not on the screen yet.}
        error {ttk::menubutton .tmbid2; .tmbid2 identify foo 1 1} {bad option "foo": must be element} NONE
        error {ttk::menubutton .tmbid3; .tmbid3 identify 1} {wrong # args: should be ".tmbid3 identify ?what? x y"} {TCL WRONGARGS}
    }
    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the widget.}
        description {
            Gives the value of OPTION. With no value from the script, the value is the default of the option. The option needs its full name.
        }
        returns {The value of the option.}
        see {{ttk::menubutton configure}}
        example {
            ttk::menubutton .tmbcg -cursor hand2
            .tmbcg cget -cursor
        } hand2
        error {ttk::menubutton .tmbcg3; .tmbcg3 cget -bogus} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
        error {ttk::menubutton .tmbcg4; .tmbcg4 cget} {wrong # args: should be ".tmbcg4 cget option"} {TCL WRONGARGS}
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
        see {{ttk::menubutton cget}}
        example {
            ttk::menubutton .tmbcf -cursor hand2
            .tmbcf configure -cursor
        } {-cursor cursor Cursor {} hand2}
        example {
            ttk::menubutton .tmbcf3
            llength [.tmbcf3 configure]
        } 14 -tcl 8.6
        example {
            ttk::menubutton .tmbcf3
            llength [.tmbcf3 configure]
        } 15 -tcl 9.1
        error {ttk::menubutton .tmbcf4; .tmbcf4 configure -cursor hand2 -style} {value for "-style" missing} {TK VALUE_MISSING}
        error {ttk::menubutton .tmbcf5; .tmbcf5 configure -bogus 1} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
    }
}
