# The widget reference: ttk::spinbox. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command ttk::spinbox {
    area ttk
    kind widget
    since 1.0.0-beta.1
    synopsis {ttk::spinbox PATHNAME ?OPTION VALUE ...?}
    summary {Makes a themed spinbox: an entry field with arrows that step a number or a value of a list.}
    description {
        Makes a themed spinbox with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. The spinbox is a `ttk::entry` with an up arrow and a down arrow. A click on an arrow, or the virtual events `<<Increment>>` and `<<Decrement>>`, steps the value and runs `-command`.

        With `-values`, a step moves to the next or the previous value of the list. With no `-values`, a step adds `-increment` to the number or subtracts it, in the range of `-from` and `-to`. A step from an empty field gives the first value. `-wrap` goes from one end of the range to the other.

        The parent of PATHNAME must exist, and PATHNAME must not. The class of the spinbox is `TSpinbox`, the name of its style. The spinbox has each option and each widget command of `ttk::entry`, and adds the options of the range and `set`.
    }
    returns {PATHNAME.}
    difference {`-placeholder` and `-placeholderforeground` are additions of ztk. Tk 8.6.16 does not have them.}
    difference {An `insert` scrolls the field to show the insert cursor. Tk 8.6.16 does not scroll the field.}
    difference {`-cursor` accepts each value with no check. Tk 8.6.16 gives an error for a cursor name that does not exist.}
    difference {The errors of `state`, `instate`, `identify`, and of a read-only option have the error code `NONE`. Tk 8.6.16 gives a code such as `TTK VALUE STATE` or `TCL WRONGARGS`.}
    difference {A bad `-format` gives the error `bad spinbox format specifier`. Tk 8.6.16 accepts each value of `-format`.}
    difference {A bad index gives the error `bad spinbox index`, as the classic `spinbox` has. Tk 8.6.16 gives `bad entry index`.}
    see {ttk::entry ttk::combobox {ttk::spinbox set}}
    binding <Key> {Inserts the character of the key at the insert cursor, in place of the selection. Tab, Return, Escape, and the keys with Control or Alt insert no text.}
    binding <Key-BackSpace> {Deletes the selection, or the character before the insert cursor.}
    binding <Key-Delete> {Deletes the selection, or the character after the insert cursor.}
    binding <Key-Left> {Moves the insert cursor one character to the left and clears the selection. With Shift, the selection grows or shrinks to the new place.}
    binding <Key-Right> {Moves the insert cursor one character to the right and clears the selection. With Shift, the selection grows or shrinks to the new place.}
    binding <Control-Key-Left> {Moves the insert cursor to the start of the word before it.}
    binding <Control-Key-Right> {Moves the insert cursor to the end of the word after it.}
    binding <Key-Home> {Moves the insert cursor to the start of the text. With Shift, the selection grows to the start. Control-a does the same as Home.}
    binding <Key-End> {Moves the insert cursor to the end of the text. With Shift, the selection grows to the end. Control-e does the same as End.}
    binding <Control-Key-b> {Moves the insert cursor one character back, on Linux. A binding of the app for a key of Emacs comes first: the key then does no edit.}
    binding <Control-Key-f> {Moves the insert cursor one character on, on Linux.}
    binding <Control-Key-h> {Does the same as BackSpace, on Linux.}
    binding <Control-Key-d> {Does the same as Delete, on Linux.}
    binding <Control-Key-k> {Deletes the text from the insert cursor to the end, on Linux.}
    binding <Button-1> {Places the insert cursor at the pointer, clears the selection, and gives the widget the focus.}
    binding <B1-Motion> {Selects the text from the place of the press to the pointer, and scrolls the text when the pointer is past an end.}
    binding <Shift-Button-1> {The selection grows or shrinks to the pointer.}
    binding <Double-Button-1> {Selects the word under the pointer.}
    binding <Triple-Button-1> {Selects all of the text.}
    binding <MouseWheel> {Steps the value up or down in a theme of Tk, such as `clam`. In the modern look the value stays.}
    binding <Shift-MouseWheel> {Scrolls the text to the left or to the right.}
    binding <FocusIn> {The insert cursor shows and blinks.}
    binding <FocusOut> {The insert cursor goes.}
    binding <Control-Key-c> {Sends `<<Copy>>`.}
    binding <Control-Key-x> {Sends `<<Cut>>`.}
    binding <Control-Key-v> {Sends `<<Paste>>`.}
    binding <Control-Key-z> {Sends `<<Undo>>`.}
    binding <Control-Key-y> {Sends `<<Redo>>`. Control-Shift-z does the same.}
    binding <Control-Key-slash> {Sends `<<SelectAll>>`.}
    binding <Control-Key-backslash> {Sends `<<SelectNone>>`.}
    event <<Copy>> {Puts the selected text on the clipboard. With `-show`, the clipboard gets no text.}
    event <<Cut>> {Puts the selected text on the clipboard and deletes it.}
    event <<Paste>> {Inserts the text of the clipboard at the insert cursor, in place of the selection.}
    event <<TraverseIn>> {Comes after the Tab key moves the focus to the widget. Selects all of the text and moves the insert cursor to the end.}
    event <<Clear>> {Deletes the selected text.}
    event <<Undo>> {Undoes the last edit.}
    event <<Redo>> {Makes the last edit that `<<Undo>>` undid again.}
    event <<SelectAll>> {Selects all of the text. `event generate .s <<SelectAll>>` sends it.}
    event <<SelectNone>> {Clears the selection.}
    binding <Key-Up> {Sends `<<Increment>>`.}
    binding <Key-Down> {Sends `<<Decrement>>`.}
    event <<Increment>> {Sets the next value of `-values`, or the value plus `-increment`, and runs the `-command` script.}
    event <<Decrement>> {Sets the value before in `-values`, or the value minus `-increment`, and runs the `-command` script.}
    state focus {The widget has the keyboard focus: the insert cursor shows, and the theme draws the focus ring.}
    state disabled {The widget ignores the keyboard and the pointer, and the theme draws it grayed.}
    state readonly {The text can be selected and copied, and no key changes it.}
    state invalid {A script turns it on with `state invalid`, as the result of a check of the value.}
    state hover {The pointer is over the widget.}
    look {{} focus disabled} -with {-textvariable ::ref::name}
    example {
        ttk::spinbox .count -from 0 -to 10 -increment 2
        .count set 4
        event generate .count <<Increment>>
        .count get
    } 6
    example {
        ttk::spinbox .day -values {Mon Tue Wed}
        .day set Mon
        event generate .day <<Increment>>
        .day get
    } Tue
    example {winfo class [ttk::spinbox .n]} TSpinbox
    error {ttk::spinbox .x -foo a} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        ttk::spinbox .twice
        ttk::spinbox .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {ttk::spinbox .no.s} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {ttk::spinbox} {wrong # args: should be "ttk::spinbox pathName ?-option value ...?"} {TCL WRONGARGS}
    option -background {
        look {{} #fde68a} -with {-textvariable ::ref::name}
        value COLOR
        type color
        default {}
        dbname windowColor
        dbclass WindowColor
        summary {The color of the field behind the text, in place of the color of the style.}
        description {
            A color is a name such as `white`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`. An empty value uses the field color of the style. With no text color from the script, from `-foreground`, a rule, or the option database, ztk draws the text black or white when the color of the theme has less than 4.5 to 1 on this color; Tk keeps the foreground ([Differences from Tk](differences/)).
        }
        example {
            ttk::spinbox .tsbbg -background lightyellow
            .tsbbg cget -background
        } lightyellow
        error {ttk::spinbox .tsbbg2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -class {
        value CLASS
        type {class name}
        default {}
        summary {The class of the widget for the option database and for the bindings, set only at creation.}
        description {
            The class name replaces the class of the style, such as `TSpinbox`, in `winfo class` and in the bind tags of the widget. Give it in the call that makes the widget. A later `configure` of the option gives an error.
        }
        example {
            ttk::spinbox .tsbcl -class Fancy
            winfo class .tsbcl
        } Fancy
        example {
            ttk::spinbox .tsbcl3
            winfo class .tsbcl3
        } TSpinbox
        error {
            ttk::spinbox .tsbcl2
            .tsbcl2 configure -class Other
        } {attempt to change read-only option} NONE
    }
    option -command {
        value SCRIPT
        type script
        default {}
        dbname command
        dbclass Command
        summary {The script that runs after each step of the value.}
        description {
            The script runs at the global level after a click on an arrow, or `<<Increment>>` or `<<Decrement>>`, changes the value. A change by typing or by `set` runs no script.
        }
        noerrors {Each string is a valid script.}
        example {
            ttk::spinbox .tsbcm -from 0 -to 5 -command {lappend ::tsblog [.tsbcm get]}
            .tsbcm set 1
            event generate .tsbcm <<Increment>>
            set ::tsblog
        } 2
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
            ttk::spinbox .tsbcu -cursor hand2
            .tsbcu cget -cursor
        } hand2
    }
    option -exportselection {
        value BOOLEAN
        type boolean
        default 1
        dbname exportSelection
        dbclass ExportSelection
        summary {Whether the selected text is also the selection of the display for other widgets and programs.}
        description {
            With a true value, a selection in the widget becomes the `PRIMARY` selection, so the `selection get` command gives it. With a false value, the selection stays inside the widget.
        }
        example {
            ttk::spinbox .tsbex -exportselection 0
            .tsbex cget -exportselection
        } 0
        error {ttk::spinbox .tsbex2 -exportselection x} {expected boolean value but got "x"} {TCL VALUE NUMBER}
    }
    option -font {
        look {TkDefaultFont TkFixedFont {Helvetica 16 bold}} -with {-textvariable ::ref::name}
        value FONT
        type font
        default TkTextFont
        dbname font
        dbclass Font
        summary {The font of the text.}
        description {
            A font name, such as `TkTextFont`, or a font description, such as `{Helvetica 12 bold}`. A larger font makes a taller widget, and `-width` counts characters of this font.
        }
        example {
            ttk::spinbox .tsbfo
            ttk::spinbox .tsbfo2 -font {Helvetica 24}
            expr {[winfo reqheight .tsbfo2] > [winfo reqheight .tsbfo]}
        } 1
        error {ttk::spinbox .tsbfo3 -font {Helvetica 12 weird}} {unknown font style "weird"} {TK LOOKUP FONT_STYLE weird}
    }
    option -foreground {
        look {{} #b91c1c #2563eb} -with {-textvariable ::ref::name}
        value COLOR
        type color
        default {}
        dbname textColor
        dbclass TextColor
        summary {The color of the text, in place of the color of the style.}
        description {The color of the text. An empty value uses the color of the style.}
        example {
            ttk::spinbox .tsbfg -foreground #123456
            .tsbfg cget -foreground
        } {#123456}
        error {ttk::spinbox .tsbfg2 -foreground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -format {
        value FORMAT
        type {format string}
        default {}
        dbname format
        dbclass Format
        summary {The format of a number after a step, in the form `%W.Pf`.}
        description {
            A step writes the new number with this format of `format`, such as `%.2f` for two digits after the point. An empty value writes the number in its shortest form.
        }
        example {
            ttk::spinbox .tsbfm -from 0 -to 1 -increment 0.25 -format %.2f
            .tsbfm set 0
            event generate .tsbfm <<Increment>>
            .tsbfm get
        } 0.25
        noerrors {ttk::spinbox stores each value with no check, as Tk does, and steps with the default format when the value is not a valid format.}
    }
    option -from {
        value NUMBER
        type double
        default 0
        dbname from
        dbclass From
        summary {The lowest number of the range.}
        description {A step down stops at this number, or goes to `-to` with `-wrap`. A step from an empty field gives this number.}
        example {
            ttk::spinbox .tsbfr -from 1 -to 9
            event generate .tsbfr <<Increment>>
            .tsbfr get
        } 1
        error {ttk::spinbox .tsbfr2 -from x} {expected floating-point number but got "x"} {TCL VALUE NUMBER}
    }
    option -increment {
        value NUMBER
        type double
        default 1
        dbname increment
        dbclass Increment
        summary {The size of one step of the number.}
        description {A step up adds this number, and a step down subtracts it.}
        example {
            ttk::spinbox .tsbin -from 0 -to 100 -increment 10
            .tsbin set 50
            event generate .tsbin <<Decrement>>
            .tsbin get
        } 40
        error {ttk::spinbox .tsbin2 -increment x} {expected floating-point number but got "x"} {TCL VALUE NUMBER}
    }
    option -invalidcommand {
        value SCRIPT
        type script
        default {}
        dbname invalidCommand
        dbclass InvalidCommand
        summary {The script that runs when the validation script gives false.}
        description {
            The script runs at the global level after `-validatecommand` gives false. It has the same `%` substitutions as `-validatecommand`. A common use is `bell`.
        }
        noerrors {Each string is a valid script.}
        example {
            ttk::spinbox .tsbic -validate key -validatecommand {string is digit %P} -invalidcommand {set ::tsbbad %S}
            .tsbic insert 0 x
            set ::tsbbad
        } x
    }
    option -justify {
        value SIDE
        type justification
        default left
        dbname justify
        dbclass Justify
        summary {The side of the field that the text lines up with, when the text is shorter than the field.}
        description {`left` puts the text at the left edge, `right` at the right edge, and `center` in the middle.}
        values {left center right}
        example {
            ttk::spinbox .tsbju -justify right
            .tsbju cget -justify
        } right
        error {ttk::spinbox .tsbju2 -justify middle} {bad justification "middle": must be left, right, or center} {TCL LOOKUP INDEX justification middle} -tcl 8.6
        error {ttk::spinbox .tsbju2 -justify middle} {bad justification "middle": must be left, right, center, or ""} {TCL LOOKUP INDEX justification middle} -tcl 9.1
    }
    option -locale {
        value LOCALE
        type locale
        default C
        dbname locale
        dbclass Locale
        tcl 9.1
        summary {The locale of the text, in Tcl 9.1 mode.}
        description {
            A language of 2 or 3 letters, with an optional script, region, and variant, or `C`. The value keeps the canonical form of Tk 9.1: `AB_cd.utf8` is `ab_CD`, `ca_es_valencia` is `ca_ES@valencia`, and `POSIX` is `C`. ztk stores the locale and does not change the text with it. Tk 9 has this option, so it exists only in Tcl 9.1 mode.
        }
        example {
            entry .locale -locale ABC_de.utf8
            .locale cget -locale
        } abc_DE
        error {entry .locale2 -locale x} {Invalid locale} NONE -tcl 9.1
    }

    option -placeholder {
        look {{} {Your name}} -with {-textvariable ::ref::empty}
        value TEXT
        type string
        default {}
        dbname placeHolder
        dbclass PlaceHolder
        summary {A hint text that shows while the field is empty.}
        description {
            The field shows the text in the color of `-placeholderforeground` while it has no text. The hint is not part of the value: `get` gives an empty string.
        }
        noerrors {Each string is a valid text.}
        example {
            ttk::spinbox .tsbph -placeholder Name
            list [.tsbph get] [.tsbph cget -placeholder]
        } {{} Name}
    }
    option -placeholderforeground {
        look {#b91c1c} -with {-textvariable ::ref::empty -placeholder {Your name}}
        value COLOR
        type color
        default {#b3b3b3}
        dbname placeholderForeground
        dbclass PlaceholderForeground
        summary {The color of the hint text of `-placeholder`.}
        description {The color of the text of `-placeholder` while the field is empty.}
        example {
            ttk::spinbox .tsbpf -placeholderforeground gray50
            .tsbpf cget -placeholderforeground
        } gray50
        error {ttk::spinbox .tsbpf2 -placeholderforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -show {
        look {{} *} -with {-textvariable ::ref::name}
        value CHAR
        type string
        default {}
        dbname show
        dbclass Show
        summary {A character that shows in place of each character of the text, such as for a password.}
        description {
            With a value, the field shows the first character of the value once for each character of the text. `get` gives the real text. An empty value shows the text.
        }
        noerrors {Each string is a valid value.}
        example {
            ttk::spinbox .tsbsh -show *
            .tsbsh insert 0 secret
            .tsbsh get
        } secret
    }
    option -state {
        look {normal disabled} -with {-textvariable ::ref::name}
        value STATE
        type string
        default normal
        dbname state
        dbclass State
        summary {Whether the user can change the text: `normal`, `readonly`, or `disabled`.}
        description {
            `readonly` sets the state flag `readonly`: the user can select and copy the text, and `insert` and `delete` make no change. `disabled` sets the flag `disabled`: the widget ignores the keyboard and the pointer and has the disabled look. `normal` clears the two flags. ztk stores each other value with no check.
        }
        choice normal {The text can change.}
        choice readonly {The text is fixed, and the user can select it.}
        choice disabled {The text is fixed, and the widget ignores the keyboard and the pointer.}
        noerrors {ztk stores each value of the option with no check, as Tk 8.6.16 does.}
        example {
            ttk::spinbox .tsbst -state readonly
            .tsbst insert 0 abc
            list [.tsbst get] [.tsbst state]
        } {{} readonly}
    }
    option -style {
        value STYLE
        type {style name}
        default {}
        dbname style
        dbclass Style
        summary {The style of the widget, such as `TSpinbox` or a style of the script such as `Accent.TSpinbox`.}
        description {
            An empty value uses the style `TSpinbox`. A style name of the script ends with the name of the base style, such as `Accent.TSpinbox`, and `ttk::style configure` and `ttk::style map` give it its options. A style with no settings looks like its base style.
        }
        noerrors {ztk stores each value of the option with no check, as Tk 8.6.16 does at creation.}
        example {
            ttk::style configure Accent.TSpinbox -foreground white
            ttk::spinbox .tsbsy -style Accent.TSpinbox
            .tsbsy cget -style
        } Accent.TSpinbox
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
            ttk::spinbox .tsbtf -takefocus 0
            .tsbtf cget -takefocus
        } 0
    }
    option -textvariable {
        value VAR
        type {variable name}
        default {}
        dbname textVariable
        dbclass Variable
        summary {A global variable that holds the text of the field.}
        description {
            The field shows the value of the global variable VAR. A change of the text sets the variable, and a change of the variable changes the text.
        }
        noerrors {Each name is a valid variable name.}
        example {
            set ::tsbname Ada
            ttk::spinbox .tsbtv -textvariable ::tsbname
            .tsbtv insert end " Lovelace"
            set ::tsbname
        } {Ada Lovelace}
    }
    option -to {
        value NUMBER
        type double
        default 0
        dbname to
        dbclass To
        summary {The highest number of the range.}
        description {A step up stops at this number, or goes to `-from` with `-wrap`.}
        example {
            ttk::spinbox .tsbto -from 0 -to 10
            .tsbto set 10
            event generate .tsbto <<Increment>>
            .tsbto get
        } 10
        error {ttk::spinbox .tsbto2 -to x} {expected floating-point number but got "x"} {TCL VALUE NUMBER}
    }
    option -validate {
        value MODE
        type mode
        default none
        dbname validate
        dbclass Validate
        summary {The events that run the validation script of `-validatecommand`.}
        description {
            The script of `-validatecommand` runs at each event of the mode. When the script gives false for a change of the text by a key, the change does not happen. An error of the script sets the mode to `none`.
        }
        choice none {No validation.}
        choice key {A change of the text by a key, `insert`, or `delete`.}
        choice focus {The widget gets or loses the focus.}
        choice focusin {The widget gets the focus.}
        choice focusout {The widget loses the focus.}
        choice all {Each of the events above.}
        example {
            ttk::spinbox .tsbva -validate key -validatecommand {string is digit %P}
            .tsbva insert 0 12
            .tsbva insert end a
            .tsbva get
        } 12
        error {ttk::spinbox .tsbva2 -validate bogus} {bad validate "bogus": must be all, key, focus, focusin, focusout, or none} {TCL LOOKUP INDEX validate bogus}
    }
    option -validatecommand {
        value SCRIPT
        type script
        default {}
        dbname validateCommand
        dbclass ValidateCommand
        summary {The validation script, which gives true for valid text.}
        description {
            Before the script runs, each `%` code in it changes to a value: `%d` is 1 for an insert, 0 for a delete, and -1 for other events. `%i` is the index of the change, `%P` the text after the change, `%s` the text before it, and `%S` the text of the insert or the delete. `%v` is the mode of `-validate`, `%V` the event (`key`, `focusin`, `focusout`, or `forced`), and `%W` the path of the widget.
        }
        noerrors {Each string is a valid script.}
        example {
            ttk::spinbox .tsbvc -validate key -validatecommand {set ::tsbargs [list %d %i %P %s %S %V]; expr 1}
            .tsbvc insert 0 ab
            set ::tsbargs
        } {1 0 ab {} ab key}
    }
    option -values {
        value LIST
        type list
        default {}
        dbname values
        dbclass Values
        summary {A list of values to step through in place of a range of numbers.}
        description {With a list, a step goes to the next or the previous element, and `-from`, `-to`, and `-increment` have no effect.}
        noerrors {ztk stores each value at `configure`, as Tk 8.6.16 does.}
        example {
            ttk::spinbox .tsbvl -values {low mid high}
            .tsbvl set mid
            event generate .tsbvl <<Increment>>
            .tsbvl get
        } high
    }
    option -width {
        look {8 20 30} -with {-textvariable ::ref::name}
        value CHARS
        type integer
        default 20
        dbname width
        dbclass Width
        summary {The width of the field in average characters of the font.}
        description {The field asks for room for this count of characters. A longer text scrolls inside the field.}
        example {
            ttk::spinbox .tsbwi -width 10
            ttk::spinbox .tsbwi30 -width 30
            expr {[winfo reqwidth .tsbwi30] > [winfo reqwidth .tsbwi]}
        } 1
        error {ttk::spinbox .tsbwi2 -width x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {ttk::spinbox .tsbwi2 -width x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -wrap {
        value BOOLEAN
        type boolean
        default 0
        dbname wrap
        dbclass Wrap
        summary {Whether a step past one end of the range goes to the other end.}
        description {With a true value, a step up from the last value gives the first value, and a step down from the first value gives the last value.}
        example {
            ttk::spinbox .tsbwr -from 0 -to 10 -wrap 1
            .tsbwr set 10
            event generate .tsbwr <<Increment>>
            .tsbwr get
        } 0
        error {ttk::spinbox .tsbwr2 -wrap x} {expected boolean value but got "x"} {TCL VALUE NUMBER}
    }
    option -xscrollcommand {
        value PREFIX
        type script
        default {}
        dbname xScrollCommand
        dbclass ScrollCommand
        summary {The command prefix that the field calls when its view changes, for a scrollbar.}
        description {
            When the visible part of the text changes, the field calls the prefix with two fractions appended: the start and the end of the visible part. Give it the `set` command of a horizontal scrollbar. The prefix also runs when the text changes.
        }
        noerrors {Each string is a valid prefix.}
        example {
            ttk::spinbox .tsbxs -width 10 -xscrollcommand {lappend ::tsbview}
            pack .tsbxs
            .tsbxs insert 0 [string repeat abc 50]
            update
            lassign [lrange $::tsbview end-1 end] first last
            expr {$last - $first < 1}
        } 1
    }
    subcommand bbox {
        synopsis {PATHNAME bbox INDEX}
        summary {Gives the box of a character of the text.}
        description {
            The box is a list of 4 integers: the x and y of the top left corner in the widget, the width, and the height. The y can be below 0 before the widget is on the screen.
        }
        returns {A list of 4 integers.}
        see {{ttk::spinbox index}}
        example {
            ttk::spinbox .tsbbb
            .tsbbb insert 0 abc
            llength [.tsbbb bbox 0]
        } 4
        error {ttk::spinbox .tsbbb2; .tsbbb2 bbox} {wrong # args: should be ".tsbbb2 bbox index"} {TCL WRONGARGS}
    }
    subcommand delete {
        synopsis {PATHNAME delete FIRST ?LAST?}
        summary {Deletes characters of the text.}
        description {
            Deletes the characters from the index FIRST up to the character before LAST. With no LAST, deletes the one character at FIRST. A LAST before FIRST deletes no character. A field with the flag `readonly` or `disabled` makes no change.
        }
        returns {An empty string.}
        see {{ttk::spinbox insert} {ttk::spinbox index}}
        example {
            ttk::spinbox .tsbde
            .tsbde insert 0 "hello world"
            .tsbde delete 0 6
            .tsbde get
        } world
        example {
            ttk::spinbox .tsbde2
            .tsbde2 insert 0 abc
            .tsbde2 delete 0 end
            .tsbde2 get
        } {}
        error {ttk::spinbox .tsbde3; .tsbde3 delete} {wrong # args: should be ".tsbde3 delete firstIndex ?lastIndex?"} {TCL WRONGARGS}
    }
    subcommand get {
        synopsis {PATHNAME get}
        summary {Gives the text of the field.}
        description {Gives the whole text, with no change by `-show` and no hint of `-placeholder`.}
        returns {The text.}
        see {{ttk::spinbox insert}}
        example {
            ttk::spinbox .tsbge
            .tsbge insert 0 hello
            .tsbge get
        } hello
        error {ttk::spinbox .tsbge2; .tsbge2 get x} {wrong # args: should be ".tsbge2 get"} {TCL WRONGARGS}
    }
    subcommand icursor {
        synopsis {PATHNAME icursor INDEX}
        summary {Moves the insert cursor before a character.}
        description {Puts the insert cursor before the character at INDEX. The index `insert` then gives that place.}
        returns {An empty string.}
        see {{ttk::spinbox index}}
        example {
            ttk::spinbox .tsbic2
            .tsbic2 insert 0 hello
            .tsbic2 icursor 2
            .tsbic2 index insert
        } 2
        error {ttk::spinbox .tsbic3; .tsbic3 icursor} {wrong # args: should be ".tsbic3 icursor pos"} {TCL WRONGARGS}
    }
    subcommand index {
        synopsis {PATHNAME index INDEX}
        summary {Gives the numeric index of an index of the field.}
        description {
            An index is a number from 0, `end` for the place after the last character, `insert` for the insert cursor, `sel.first` and `sel.last` for the ends of the selection, or `@X` for the character at the x pixel X. A number past the end is the end.
        }
        returns {An integer.}
        see {{ttk::spinbox icursor} {ttk::spinbox selection}}
        example {
            ttk::spinbox .tsbix
            .tsbix insert 0 hello
            list [.tsbix index end] [.tsbix index 2] [.tsbix index 99]
        } {5 2 5}
        error {ttk::spinbox .tsbix2; .tsbix2 index bogus} {bad entry index "bogus"} {TTK ENTRY INDEX}
    }
    subcommand insert {
        synopsis {PATHNAME insert INDEX TEXT}
        summary {Inserts a text before a character.}
        description {
            Inserts TEXT before the character at INDEX. An INDEX past the end adds the text at the end. A field with the flag `readonly` or `disabled` makes no change. With `-validate key`, the validation script can stop the insert.
        }
        returns {An empty string.}
        see {{ttk::spinbox delete} {ttk::spinbox get}}
        example {
            ttk::spinbox .tsbin
            .tsbin insert 0 world
            .tsbin insert 0 "hello "
            .tsbin insert end !
            .tsbin get
        } {hello world!}
        error {ttk::spinbox .tsbin2; .tsbin2 insert 0} {wrong # args: should be ".tsbin2 insert index text"} {TCL WRONGARGS}
    }
    subcommand selection {
        synopsis {PATHNAME selection clear}
        synopsis {PATHNAME selection present}
        synopsis {PATHNAME selection range START END}
        summary {Gives, sets, or clears the selected text of the field.}
        description {
            `clear` clears the selection. `present` gives 1 when the field has selected text, else 0. `range` selects the characters from START up to the character before END.
        }
        returns {An empty string, or 1 or 0 for `present`.}
        see {{ttk::spinbox index}}
        example {
            ttk::spinbox .tsbse
            .tsbse insert 0 hello
            .tsbse selection range 1 3
            list [.tsbse selection present] [.tsbse index sel.first] [.tsbse index sel.last]
        } {1 1 3}
        example {
            .tsbse selection clear
            .tsbse selection present
        } 0
        error {ttk::spinbox .tsbse2; .tsbse2 selection range 0} {wrong # args: should be ".tsbse2 selection range start end"} {TCL WRONGARGS}
        error {ttk::spinbox .tsbse3; .tsbse3 selection bogus} {bad command "bogus": must be clear, present, or range} {TCL LOOKUP INDEX command bogus}
    }
    subcommand set {
        synopsis {PATHNAME set VALUE}
        summary {Sets the text of the field.}
        description {
            Replaces the text with VALUE. The value does not need to be in the range or in `-values`. `set` runs no `-command`.
        }
        returns {An empty string.}
        see {{ttk::spinbox get}}
        example {
            ttk::spinbox .tsbse -from 0 -to 5
            .tsbse set 99
            .tsbse get
        } 99
        error {ttk::spinbox .tsbse2; .tsbse2 set} {wrong # args: should be ".tsbse2 set value"} {TCL WRONGARGS}
    }
    subcommand validate {
        synopsis {PATHNAME validate}
        summary {Runs the validation script now and gives its result.}
        description {
            Runs `-validatecommand` with the event `forced`, in each mode of `-validate`, also `none`. A false result runs `-invalidcommand`. With no `-validatecommand`, the result is 1.
        }
        returns {1 or 0.}
        see {{ttk::spinbox configure}}
        example {
            ttk::spinbox .tsbvd -validatecommand {string is digit %P}
            .tsbvd insert 0 abc
            .tsbvd validate
        } 0
        example {
            ttk::spinbox .tsbvd2
            .tsbvd2 validate
        } 1
        error {ttk::spinbox .tsbvd3; .tsbvd3 validate x} {wrong # args: should be ".tsbvd3 validate"} {TCL WRONGARGS}
    }
    subcommand xview {
        synopsis {PATHNAME xview}
        synopsis {PATHNAME xview INDEX}
        synopsis {PATHNAME xview moveto FRACTION}
        synopsis {PATHNAME xview scroll COUNT units|pages}
        summary {Gives or moves the visible part of a text longer than the field.}
        description {
            With no argument, gives two fractions: the start and the end of the visible part of the text. With INDEX, scrolls so that the character at INDEX is at the left edge. `moveto` puts the fraction FRACTION of the text at the left edge. `scroll` moves by COUNT characters or COUNT widths of the field.
        }
        returns {Two fractions, or an empty string.}
        see {{ttk::spinbox configure}}
        example {
            ttk::spinbox .tsbxv
            .tsbxv xview
        } {0.0 1.0}
        example {
            ttk::spinbox .tsbxv2 -width 5
            pack .tsbxv2
            .tsbxv2 insert 0 [string repeat abc 50]
            .tsbxv2 xview moveto 0
            update
            lindex [.tsbxv2 xview] 0
        } 0.0
        error {ttk::spinbox .tsbxv3; .tsbxv3 xview foo} {bad entry index "foo"} {TTK ENTRY INDEX}
    }
    subcommand state {
        synopsis {PATHNAME state ?STATESPEC?}
        summary {Gives the state flags of the widget, or turns flags on and off.}
        description {
            With no argument, gives the list of the flags that are on. The flags are `active`, `disabled`, `focus`, `pressed`, `selected`, `background`, `alternate`, `invalid`, `readonly`, `hover`, and the user flags `user1` to `user6`.

            STATESPEC is a list of flags. A flag turns on, and a flag with a `!` before it turns off. The result is a spec that undoes the change: the flags that changed, each with the opposite form. A script can give that result to `state` to restore the old flags.
        }
        returns {The flags that are on, or a spec that undoes the change.}
        see {{ttk::spinbox instate}}
        example {
            ttk::spinbox .tsbsx
            .tsbsx state {disabled}
        } !disabled
        example {
            ttk::spinbox .tsbsx2
            .tsbsx2 state {disabled invalid}
            .tsbsx2 instate {disabled invalid}
        } 1
        example {
            ttk::spinbox .tsbsx3
            set undo [.tsbsx3 state readonly]
            .tsbsx3 state $undo
            .tsbsx3 instate readonly
        } 0
        error {ttk::spinbox .tsbsx4; .tsbsx4 state bogus} {Invalid state name bogus} {TTK VALUE STATE}
        error {ttk::spinbox .tsbsx5; .tsbsx5 state a b} {wrong # args: should be ".tsbsx5 state state-spec"} {TCL WRONGARGS}
    }
    subcommand instate {
        synopsis {PATHNAME instate STATESPEC ?SCRIPT?}
        summary {Tests the state flags of the widget, and runs a script when they match.}
        description {
            STATESPEC is a list of flags, each with an optional `!` before it. The spec matches when each plain flag is on and each flag with `!` is off. With no SCRIPT, gives 1 for a match and 0 for no match. With SCRIPT, runs it at the global level on a match and gives its result, else gives an empty string.
        }
        returns {1 or 0, or the result of SCRIPT.}
        see {{ttk::spinbox state}}
        example {
            ttk::spinbox .tsbis
            .tsbis state disabled
            list [.tsbis instate disabled] [.tsbis instate !disabled]
        } {1 0}
        example {
            ttk::spinbox .tsbis2
            .tsbis2 instate !disabled {list ok}
        } ok
        error {ttk::spinbox .tsbis3; .tsbis3 instate} {wrong # args: should be ".tsbis3 instate state-spec ?script?"} {TCL WRONGARGS}
        error {ttk::spinbox .tsbis4; .tsbis4 instate bogus} {Invalid state name bogus} {TTK VALUE STATE}
    }
    subcommand identify {
        synopsis {PATHNAME identify ?element? X Y}
        summary {Gives the name of the element of the widget at a point.}
        description {
            X and Y are pixels from the top left corner of the widget. The result is the name of the element at that point, such as `textarea`. A point outside the widget, or a widget that is not on the screen, gives an empty string. The word `element` before X and Y gives the same result.
        }
        returns {The name of an element, or an empty string.}
        see {{ttk::spinbox state}}
        example {
            ttk::spinbox .tsbid
            .tsbid identify 5 5
        } {} -note {The widget is not on the screen yet.}
        error {ttk::spinbox .tsbid2; .tsbid2 identify foo 1 1} {bad option "foo": must be element} NONE
        error {ttk::spinbox .tsbid3; .tsbid3 identify 1} {wrong # args: should be ".tsbid3 identify ?what? x y"} {TCL WRONGARGS}
    }
    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the widget.}
        description {
            Gives the value of OPTION. With no value from the script, the value is the default of the option. The option needs its full name.
        }
        returns {The value of the option.}
        see {{ttk::spinbox configure}}
        example {
            ttk::spinbox .tsbcg -cursor hand2
            .tsbcg cget -cursor
        } hand2
        error {ttk::spinbox .tsbcg3; .tsbcg3 cget -bogus} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
        error {ttk::spinbox .tsbcg4; .tsbcg4 cget} {wrong # args: should be ".tsbcg4 cget option"} {TCL WRONGARGS}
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
        see {{ttk::spinbox cget}}
        example {
            ttk::spinbox .tsbcf -cursor hand2
            .tsbcf configure -cursor
        } {-cursor cursor Cursor {} hand2}
        example {
            ttk::spinbox .tsbcf3
            llength [.tsbcf3 configure]
        } 24 -tcl 8.6
        example {
            ttk::spinbox .tsbcf3
            llength [.tsbcf3 configure]
        } 27 -tcl 9.1
        error {ttk::spinbox .tsbcf4; .tsbcf4 configure -cursor hand2 -style} {value for "-style" missing} {TK VALUE_MISSING}
        error {ttk::spinbox .tsbcf5; .tsbcf5 configure -bogus 1} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
    }
}
