# The widget reference: listbox. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command listbox {
    area widgets
    kind widget
    since 1.0.0-beta.1
    synopsis {listbox PATHNAME ?OPTION VALUE ...?}
    summary {Makes a listbox: a widget that shows a list of text items and lets the user select items.}
    description {
        Makes a listbox widget with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. Each item is one line of text. The user selects items with the mouse and the keys, by the rules of `-selectmode`, and `curselection` gives the indices of the selected items. With `-listvariable`, a global variable holds the list of the items.

        The parent of PATHNAME must exist, and PATHNAME must not. A listbox is a `Listbox` in CSS and for the option database, and `ztk::class` gives it a style class for a stylesheet.

        Many widget commands take an index of an item. An index is one of these forms:

        - A number from 0. A number past the end gives the index of the end.
        - `end`: the place after the last item. In `get`, `delete`, and `activate`, it is the last item.
        - `active`: the active item, which `activate` and the arrow keys set.
        - `anchor`: the anchor of the selection, which `selection anchor` and a click set.
        - `@X,Y`: the item at the pixel X,Y in the listbox.

        The selection of the listbox sends the virtual event `<<ListboxSelect>>` when the user changes it.
    }
    returns {PATHNAME.}
    difference {An error of a widget command, such as a bad index or a wrong count of arguments, has the `-errorcode` `NONE`. Tk 8.6.16 gives a code such as `TK VALUE LISTBOX_INDEX` or `TCL WRONGARGS`.}
    difference {`xview scroll` and `yview scroll` move the view over 160 ms. `nearest` gives the item of the final view at once, as in Tk.}
    difference {The selection of a listbox is not the `PRIMARY` selection, so `selection get` gives an error. In Tk 8.6.16, with `-exportselection 1`, `selection get` gives the selected items.}
    difference {`-exportselection`, `-setgrid`, `-highlightbackground`, and `-highlightcolor` are stored with no effect.}
    difference {`-emptytext` is an addition of ztk. Tk 8.6.16 has no such option.}
    difference {The rows have the height of the theme, so `bbox` and `nearest` give other values than Tk.}
    see {scrollbar entry label frame {listbox insert} {listbox curselection} {listbox configure}}
    example {
        listbox .fruits
        .fruits insert end apple pear plum
        .fruits get 0 end
    } {apple pear plum}
    example {
        listbox .colors -selectmode multiple
        .colors insert end red green blue
        .colors selection set 0
        .colors selection set 2
        .colors curselection
    } {0 2}
    example {winfo class [listbox .go]} Listbox
    error {listbox .x -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        listbox .twice
        listbox .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {listbox .no.b} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {listbox} {wrong # args: should be "listbox pathName ?-option value ...?"} {TCL WRONGARGS}
    option -activestyle {
        value WORD
        type activestyle
        default dotbox
        dbname activeStyle
        dbclass ActiveStyle
        summary {How the listbox marks its active item.}
        description {
            `dotbox` draws a dotted box around the active item, `underline` underlines it, and `none` draws no mark. The active item is the item of `activate` and of the keyboard.
        }
        values {dotbox none underline}
        example {
            listbox .activestyle -activestyle none
            .activestyle cget -activestyle
        } none
        error {listbox .activestyle2 -activestyle bogus} {bad activestyle "bogus": must be dotbox, none, or underline} {TCL LOOKUP INDEX activestyle bogus}
    }
    option -background {
        look {#fde68a #bfdbfe} -with {-height 4 -width 12}
        value COLOR
        type color
        default {#ffffff}
        dbname background
        dbclass Background
        summary {The background color of the listbox.}
        description {
            The color behind the content. `-bg` is the same option. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`. With no text color from the script, from `-foreground`, a rule, or the option database, ztk draws the text black or white when the color of the theme has less than 4.5 to 1 on this color; Tk keeps the foreground ([Differences from Tk](differences/)).
        }
        example {
            listbox .background -background {#336699}
            .background cget -background
        } {#336699}
        error {listbox .background2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -borderwidth {
        look {0 1 4} -with {-height 4 -width 12 -relief solid}
        value DISTANCE
        type {screen distance}
        default 1
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border of the listbox.}
        description {
            The width of the border around the listbox. `-bd` is the same option. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            listbox .borderwidth -borderwidth 4
            .borderwidth cget -borderwidth
        } 4
        error {listbox .borderwidth2 -borderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {listbox .borderwidth2 -borderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default {}
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the listbox.}
        description {
            A cursor name of Tk, such as `hand2` or `xterm`. A value that starts with `@` names a file. An empty value uses the cursor of the parent.
        }
        example {
            listbox .cursor -cursor hand2
            .cursor cget -cursor
        } hand2
        error {listbox .cursor2 -cursor nocursor} {bad cursor spec "nocursor"} {TK VALUE CURSOR}
    }
    option -disabledforeground {
        look {#888888 #b91c1c} -with {-height 4 -width 12 -state disabled}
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
            listbox .disabledforeground -disabledforeground {#336699}
            .disabledforeground cget -disabledforeground
        } {#336699}
        error {listbox .disabledforeground2 -disabledforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -exportselection {
        value BOOLEAN
        type boolean
        default 1
        dbname exportSelection
        dbclass ExportSelection
        summary {Whether the selection of the listbox is also the selection of the application.}
        description {
            In Tk, a true value makes a selection in the listbox the `PRIMARY` selection, and `selection get` gives it. ztk stores the value with no effect: the selection of the listbox is not the `PRIMARY` selection.
        }
        example {
            listbox .exportselection -exportselection 0
            .exportselection cget -exportselection
        } 0
        error {listbox .exportselection2 -exportselection maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -font {
        look {TkDefaultFont TkFixedFont {Helvetica 16 bold}} -with {-height 4 -width 12}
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
            listbox .font -font {Helvetica 12 bold}
            .font cget -font
        } {Helvetica 12 bold}
        error {listbox .font2 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE INTEGER} -tcl 8.6
        error {listbox .font2 -font {Helvetica big}} {expected integer but got "big"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -foreground {
        look {#b91c1c #2563eb} -with {-height 4 -width 12}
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
            listbox .foreground -foreground {#336699}
            .foreground cget -foreground
        } {#336699}
        error {listbox .foreground2 -foreground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -height {
        look {2 4} -with {-width 12}
        value LINES
        type integer
        default 10
        dbname height
        dbclass Height
        summary {The height of the listbox in items.}
        description {
            The listbox asks for room for this count of items. 0 or less makes the listbox as tall as all of its items.
        }
        example {
            listbox .height -height 5
            .height cget -height
        } 5
        error {listbox .height2 -height x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {listbox .height2 -height x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -highlightbackground {
        value COLOR
        type color
        default {#d9d9d9}
        dbname highlightBackground
        dbclass HighlightBackground
        summary {The color of the focus ring while the listbox has no focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the listbox does not have the focus. ztk stores the value with no effect.
        }
        example {
            listbox .highlightbackground -highlightbackground {#336699}
            .highlightbackground cget -highlightbackground
        } {#336699}
        error {listbox .highlightbackground2 -highlightbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightcolor {
        value COLOR
        type color
        default {#000000}
        dbname highlightColor
        dbclass HighlightColor
        summary {The color of the focus ring while the listbox has the focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the listbox has the focus. ztk stores the value with no effect.
        }
        example {
            listbox .highlightcolor -highlightcolor {#336699}
            .highlightcolor cget -highlightcolor
        } {#336699}
        error {listbox .highlightcolor2 -highlightcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightthickness {
        value DISTANCE
        type {screen distance}
        default 1
        dbname highlightThickness
        dbclass HighlightThickness
        summary {The width of the focus ring, in the look of Tk on X11.}
        description {
            The width of the ring around the listbox that shows the focus. The modern theme draws the focus with the stylesheet.
        }
        example {
            listbox .highlightthickness -highlightthickness 4
            .highlightthickness cget -highlightthickness
        } 4
        error {listbox .highlightthickness2 -highlightthickness x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {listbox .highlightthickness2 -highlightthickness x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -justify {
        look {left center right} -with {-height 4 -width 12}
        value SIDE
        type justification
        default left
        dbname justify
        dbclass Justify
        summary {The alignment of the items in the listbox.}
        description {
            The place of each item in a listbox wider than the item: at the left side, in the middle, or at the right side.
        }
        values {left right center}
        example {
            listbox .justify -justify right
            .justify cget -justify
        } right
        error {listbox .justify2 -justify middle} {bad justification "middle": must be left, right, or center} {TCL LOOKUP INDEX justification middle}
    }
    option -inactiveselectbackground {
        value COLOR
        type color
        default {}
        dbname inactiveSelectBackground
        dbclass Foreground
        tcl 9.1
        summary {The background color of the selected items when the listbox has no focus, in Tcl 9.1 mode.}
        description {
            When the listbox does not have the focus and `-inactiveselectbackground` is not empty, the selected items get `-inactiveselectbackground`, and `-inactiveselectforeground` when it is not empty. An empty value keeps the colors of the selection. Tk 9 has this option, so it exists only in Tcl 9.1 mode.
        }
        example {
            listbox .inactiveselectbackground -inactiveselectbackground #110022
            .inactiveselectbackground cget -inactiveselectbackground
        } #110022
        error {listbox .inactiveselectbackground2 -inactiveselectbackground bogus} {unknown color name "bogus"} {TK LOOKUP COLOR bogus} -tcl 9.1
    }
    option -inactiveselectforeground {
        value COLOR
        type color
        default {}
        dbname inactiveSelectForeground
        dbclass Background
        tcl 9.1
        summary {The text color of the selected items when the listbox has no focus, in Tcl 9.1 mode.}
        description {
            When the listbox does not have the focus and `-inactiveselectbackground` is not empty, the selected items get `-inactiveselectbackground`, and `-inactiveselectforeground` when it is not empty. An empty value keeps the colors of the selection. Tk 9 has this option, so it exists only in Tcl 9.1 mode.
        }
        example {
            listbox .inactiveselectforeground -inactiveselectforeground #110022
            .inactiveselectforeground cget -inactiveselectforeground
        } #110022
        error {listbox .inactiveselectforeground2 -inactiveselectforeground bogus} {unknown color name "bogus"} {TK LOOKUP COLOR bogus} -tcl 9.1
    }
    option -relief {
        look {flat raised sunken groove ridge solid} -with {-height 4 -width 12 -borderwidth 4} -note {The modern theme draws each relief but `flat` with the same border.}
        value RELIEF
        type relief
        default sunken
        dbname relief
        dbclass Relief
        summary {The 3-D look of the border.}
        description {
            The style of the border: `raised` and `sunken` look 3-D, and `groove` and `ridge` are lines. The theme draws the border, and the CSS of the theme can give a relief its own look with `border-style`.
        }
        values {flat groove raised ridge solid sunken}
        example {
            listbox .relief -relief groove
            .relief cget -relief
        } groove
        error {listbox .relief2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy}
    }
    option -selectbackground {
        look {#fde68a #bfdbfe} -with {-height 4 -width 12}
        value COLOR
        type color
        default {#c3c3c3}
        dbname selectBackground
        dbclass Foreground
        summary {The background color of the selected text.}
        description {
            The color behind the characters of the selection. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            listbox .selectbackground -selectbackground {#336699}
            .selectbackground cget -selectbackground
        } {#336699}
        error {listbox .selectbackground2 -selectbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -selectborderwidth {
        value DISTANCE
        type {screen distance}
        default 0
        dbname selectBorderWidth
        dbclass BorderWidth
        summary {The width of the border around the selection.}
        description {
            The width of a 3-D border around each selected item. The rows of the listbox are higher by twice this width.
        }
        example {
            listbox .selectborderwidth -selectborderwidth 4
            .selectborderwidth cget -selectborderwidth
        } 4
        error {listbox .selectborderwidth2 -selectborderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {listbox .selectborderwidth2 -selectborderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -selectforeground {
        look {#b91c1c #2563eb} -with {-height 4 -width 12}
        value COLOR
        type color
        default {#000000}
        dbname selectForeground
        dbclass Background
        summary {The text color of the selected text.}
        description {
            The color of the characters of the selection.
        }
        example {
            listbox .selectforeground -selectforeground {#336699}
            .selectforeground cget -selectforeground
        } {#336699}
        error {listbox .selectforeground2 -selectforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -selectmode {
        value MODE
        type string
        default browse
        dbname selectMode
        dbclass SelectMode
        summary {How the mouse selects items.}
        description {
            `browse` and `single` allow one selected item. `multiple` makes each click add or remove an item. `extended` selects one item with a click, a range with a drag or Shift, and more items with Control. The modes change only the bindings of the mouse and the keys: `selection set` can select more items in each mode.
        }
        example {
            listbox .selectmode -selectmode multiple
            .selectmode cget -selectmode
        } multiple
        noerrors {ztk stores each value with no check, as Tk 8.6.16 does.}
    }
    option -setgrid {
        value BOOLEAN
        type boolean
        default 0
        dbname setGrid
        dbclass SetGrid
        summary {Whether the listbox sets a grid for the size of its toplevel.}
        description {
            In Tk, a true value makes the window manager resize the toplevel in steps of one line and one character. ztk stores the value with no effect.
        }
        example {
            listbox .setgrid -setgrid 1
            .setgrid cget -setgrid
        } 1
        error {listbox .setgrid2 -setgrid maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -state {
        look {normal disabled} -with {-height 4 -width 12}
        value STATE
        type state
        default normal
        dbname state
        dbclass State
        summary {Whether the user and a script can change the items and the selection.}
        description {
            `disabled` blocks `insert`, `delete`, and the changes of the selection, and draws the text with `-disabledforeground`.
        }
        values {disabled normal}
        example {
            listbox .state -state disabled
            .state cget -state
        } disabled
        error {listbox .state2 -state busy} {bad state "busy": must be disabled or normal} {TCL LOOKUP INDEX state busy}
    }
    option -takefocus {
        value TEXT
        type string
        default {}
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the listbox.}
        description {
            `1` puts the listbox in the order of the Tab key, and `0` leaves it out. An empty value uses the default rule of Tk for the widget. In Tk the value can also be a script, and its result is the answer. ztk stores each value with no check.
        }
        example {
            listbox .takefocus -takefocus 1
            .takefocus cget -takefocus
        } 1
        noerrors {ztk stores each value of the option with no check.}
    }
    option -width {
        look {6 12 20} -with {-height 4}
        value CHARS
        type integer
        default 20
        dbname width
        dbclass Width
        summary {The width of the listbox in average characters of the font.}
        description {
            0 or less makes the listbox as wide as its longest item.
        }
        example {
            listbox .width -width 5
            .width cget -width
        } 5
        error {listbox .width2 -width x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {listbox .width2 -width x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -xscrollcommand {
        value SCRIPT
        type script
        default {}
        dbname xScrollCommand
        dbclass ScrollCommand
        summary {A command prefix that the listbox calls when its horizontal view changes.}
        description {
            The listbox calls the prefix with two fractions, the first and the last visible part of the content, from 0 to 1. The usual value is `{.sb set}` for a scrollbar `.sb`.
        }
        example {
            listbox .xscrollcommand -xscrollcommand {set ::done 1}
            .xscrollcommand cget -xscrollcommand
        } {set ::done 1}
        noerrors {ztk stores each value of the option with no check.}
    }
    option -yscrollcommand {
        value SCRIPT
        type script
        default {}
        dbname yScrollCommand
        dbclass ScrollCommand
        summary {A command prefix that the listbox calls when its vertical view changes.}
        description {
            The listbox calls the prefix with two fractions, the first and the last visible part of the content, from 0 to 1. The usual value is `{.sb set}` for a scrollbar `.sb`.
        }
        example {
            listbox .yscrollcommand -yscrollcommand {set ::done 1}
            .yscrollcommand cget -yscrollcommand
        } {set ::done 1}
        noerrors {ztk stores each value of the option with no check.}
    }
    option -listvariable {
        value VAR
        type {variable name}
        default {}
        dbname listVariable
        dbclass Variable
        summary {A global variable whose value is the list of the items.}
        description {
            The listbox shows the elements of the list in the variable, and changes its items when the variable changes. `insert` and `delete` change the variable too.
        }
        example {
            set fruits {apple pear plum}
            listbox .listvariable -listvariable fruits
            .listvariable get 0 end
        } {apple pear plum}
        example {
            listbox .listvariable2 -listvariable colors
            .listvariable2 insert end red blue
            set colors
        } {red blue}
        noerrors {Each name is a valid variable name.}
    }
    option -emptytext {
        value TEXT
        type string
        default {}
        dbname emptyText
        dbclass EmptyText
        summary {A text that the listbox shows while it has no items.}
        description {
            The listbox shows the text while it is empty. The text is not an item. This option is an addition of ztk.
        }
        example {
            listbox .emptytext -emptytext {No items}
            .emptytext cget -emptytext
        } {No items}
        noerrors {Each string is a valid text.}
    }

    subcommand activate {
        synopsis {PATHNAME activate INDEX}
        summary {Makes the item at INDEX the active item.}
        description {
            The active item has the mark of `-activestyle` while the listbox has the focus, and the index `active` gives it. An index past the end activates the last item.
        }
        returns {An empty string.}
        see {{listbox index}}
        example {
            listbox .ac
            .ac insert end a b c
            .ac activate 1
            .ac index active
        } 1
        error {listbox .ac2; .ac2 activate} {wrong # args: should be ".ac2 activate index"} {TCL WRONGARGS}
    }

    subcommand bbox {
        synopsis {PATHNAME bbox INDEX}
        summary {Gives the box of the text of the item at INDEX.}
        description {
            Gives four integers: the x and the y of the top left corner of the text of the item, its width, and its height, in pixels from the corner of the listbox. An item out of the view, or an index with no item, gives an empty list.
        }
        returns {A list of four integers, or an empty list.}
        see {{listbox nearest} {listbox see}}
        example {
            listbox .bb
            .bb bbox 0
        } {} -note {The listbox has no item.}
        error {listbox .bb2; .bb2 bbox} {wrong # args: should be ".bb2 bbox index"} {TCL WRONGARGS}
    }

    subcommand curselection {
        synopsis {PATHNAME curselection}
        summary {Gives the indices of the selected items.}
        description {
            Gives the index of each selected item, in increasing order. With no selection, gives an empty list.
        }
        returns {A list of integers.}
        see {{listbox selection} {listbox get}}
        example {
            listbox .cs
            .cs insert end a b c d
            .cs selection set 1 2
            .cs curselection
        } {1 2}
        error {listbox .cs2; .cs2 curselection x} {wrong # args: should be ".cs2 curselection"} {TCL WRONGARGS}
    }

    subcommand delete {
        synopsis {PATHNAME delete FIRST ?LAST?}
        summary {Deletes the items from FIRST to LAST.}
        description {
            Deletes the items from the index FIRST to the index LAST, both included. With no LAST, deletes the one item at FIRST. A listbox with `-state disabled` keeps its items.
        }
        returns {An empty string.}
        see {{listbox insert}}
        example {
            listbox .de
            .de insert end a b c d
            .de delete 1 2
            .de get 0 end
        } {a d}
        example {
            listbox .de2
            .de2 insert end a b c
            .de2 delete end
            .de2 get 0 end
        } {a b}
        error {listbox .de3; .de3 delete} {wrong # args: should be ".de3 delete firstIndex ?lastIndex?"} {TCL WRONGARGS}
        error {listbox .de4; .de4 delete foo} {bad listbox index "foo": must be active, anchor, end, @x,y, or a number} {TK VALUE LISTBOX_INDEX} -tcl 8.6
        error {listbox .de4; .de4 delete foo} {bad listbox index "foo": must be active, anchor, end, @x,y, or an index} {TK VALUE LISTBOX_INDEX} -tcl 9.1
    }

    subcommand get {
        synopsis {PATHNAME get FIRST ?LAST?}
        summary {Gives the item at FIRST, or the items from FIRST to LAST.}
        description {
            With one index, gives the text of that item, or an empty string when the index has no item. With two indices, gives a list of the items from FIRST to LAST, both included.
        }
        returns {The text of one item, or a list of items.}
        see {{listbox curselection}}
        example {
            listbox .ge
            .ge insert end red green blue
            .ge get 1
        } green
        example {
            listbox .ge2
            .ge2 insert end red green blue
            .ge2 get 0 end
        } {red green blue}
        error {listbox .ge3; .ge3 get} {wrong # args: should be ".ge3 get firstIndex ?lastIndex?"} {TCL WRONGARGS}
    }

    subcommand index {
        synopsis {PATHNAME index INDEX}
        summary {Gives the number of the item that INDEX names.}
        description {
            Changes an index of any form to a number from 0. `end` gives the count of the items.
        }
        returns {An integer.}
        see {{listbox size}}
        example {
            listbox .ix
            .ix insert end a b c
            .ix index end
        } 3
        error {listbox .ix2; .ix2 index foo} {bad listbox index "foo": must be active, anchor, end, @x,y, or a number} {TK VALUE LISTBOX_INDEX} -tcl 8.6
        error {listbox .ix2; .ix2 index foo} {bad listbox index "foo": must be active, anchor, end, @x,y, or an index} {TK VALUE LISTBOX_INDEX} -tcl 9.1
        error {listbox .ix3; .ix3 index} {wrong # args: should be ".ix3 index index"} {TCL WRONGARGS}
    }

    subcommand insert {
        synopsis {PATHNAME insert INDEX ?ITEM ...?}
        summary {Inserts each ITEM before the item at INDEX.}
        description {
            Puts the items into the listbox, in order, before INDEX. `end` adds them after the last item. A listbox with `-state disabled` keeps its items.
        }
        returns {An empty string.}
        see {{listbox delete} {listbox get}}
        example {
            listbox .in
            .in insert end b c
            .in insert 0 a
            .in get 0 end
        } {a b c}
        error {listbox .in2; .in2 insert} {wrong # args: should be ".in2 insert index ?element ...?"} {TCL WRONGARGS}
    }

    subcommand itemcget {
        synopsis {PATHNAME itemcget INDEX OPTION}
        summary {Gives the value of an option of one item.}
        description {
            An item has the options `-background`, `-foreground`, `-selectbackground`, and `-selectforeground`. An empty value uses the option of the listbox.
        }
        returns {The value of the option of the item.}
        see {{listbox itemconfigure}}
        example {
            listbox .ic
            .ic insert end a b
            .ic itemconfigure 1 -foreground red
            .ic itemcget 1 -foreground
        } red
        error {listbox .ic2; .ic2 insert end a; .ic2 itemcget 0 -foo} {unknown option "-foo"} {NONE}
        error {listbox .ic3; .ic3 itemcget 4 -background} {item number "4" out of range} {TK LISTBOX ITEM_INDEX}
        error {listbox .ic4; .ic4 itemcget 0} {wrong # args: should be ".ic4 itemcget index option"} {TCL WRONGARGS}
    }

    subcommand itemconfigure {
        synopsis {PATHNAME itemconfigure INDEX ?OPTION? ?VALUE? ?OPTION VALUE ...?}
        summary {Gives or sets the options of one item.}
        description {
            With no OPTION, gives a list with an entry for each option of the item. With one OPTION, gives its entry: the option, two empty strings, an empty default, and the value. With pairs of options and values, sets each option of the item.

            The options of an item are `-background` (`-bg`), `-foreground` (`-fg`), `-selectbackground`, and `-selectforeground`. Each one is a color, and an empty value uses the option of the listbox.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{listbox itemcget}}
        example {
            listbox .icf
            .icf insert end a
            .icf itemconfigure 0 -background yellow
            .icf itemconfigure 0 -background
        } {-background {} {} {} yellow}
        error {listbox .icf2; .icf2 insert end a; .icf2 itemconfigure 0 -foo 1} {unknown option "-foo"} {NONE}
        error {listbox .icf3; .icf3 itemconfigure 2 -bg red} {item number "2" out of range} {TK LISTBOX ITEM_INDEX}
    }

    subcommand nearest {
        synopsis {PATHNAME nearest Y}
        summary {Gives the index of the visible item nearest to the pixel row Y.}
        description {
            Y is a distance in pixels from the top of the listbox. The result is the index of the visible item at that row, or of the nearest visible item. A listbox with no items gives -1.
        }
        returns {An integer.}
        see {{listbox bbox}}
        example {
            listbox .ne
            .ne insert end a b c
            .ne nearest 0
        } 0
        error {listbox .ne2; .ne2 nearest} {wrong # args: should be ".ne2 nearest y"} {TCL WRONGARGS}
    }

    subcommand scan {
        synopsis {PATHNAME scan mark X Y}
        synopsis {PATHNAME scan dragto X Y}
        summary {Scrolls the listbox by a drag of the mouse.}
        description {
            `scan mark` keeps the point X,Y and the current view. `scan dragto` then scrolls the view by 10 times the distance from that mark to X,Y. The bindings of the middle button use it.
        }
        returns {An empty string.}
        see {{listbox yview}}
        example {
            listbox .sc
            .sc scan mark 0 0
            .sc scan dragto 0 10
        } {}
        error {listbox .sc2; .sc2 scan mark 1} {wrong # args: should be ".sc2 scan mark|dragto x y"} {TCL WRONGARGS}
    }

    subcommand see {
        synopsis {PATHNAME see INDEX}
        summary {Scrolls the listbox so that the item at INDEX is visible.}
        description {
            When the item is out of the view, the listbox scrolls to show it. A visible item keeps the view.
        }
        returns {An empty string.}
        see {{listbox yview}}
        example {
            listbox .se -height 3
            .se insert end a b c d e f g h
            .se see 7
        } {}
        error {listbox .se2; .se2 see} {wrong # args: should be ".se2 see index"} {TCL WRONGARGS}
    }

    subcommand selection {
        synopsis {PATHNAME selection anchor INDEX}
        synopsis {PATHNAME selection clear FIRST ?LAST?}
        synopsis {PATHNAME selection includes INDEX}
        synopsis {PATHNAME selection set FIRST ?LAST?}
        summary {Reads or changes the selected items.}
        description {
            Each form works on the selection of the listbox:

            - `anchor`: sets the anchor of the selection to INDEX, for the index `anchor`.
            - `clear`: deselects the items from FIRST to LAST, both included, or the one item at FIRST.
            - `includes`: gives 1 when the item at INDEX is selected, and 0 when it is not.
            - `set`: selects the items from FIRST to LAST, both included, or the one item at FIRST. Other selected items stay selected.

            These forms send no `<<ListboxSelect>>` event. A listbox with `-state disabled` keeps its selection.
        }
        returns {1 or 0 for `includes`, and an empty string for the other forms.}
        see {{listbox curselection}}
        example {
            listbox .sl
            .sl insert end a b c d
            .sl selection set 0 2
            .sl selection clear 1
            .sl curselection
        } {0 2}
        example {
            listbox .sl2
            .sl2 insert end a b
            .sl2 selection set 1
            .sl2 selection includes 1
        } 1
        error {listbox .sl3; .sl3 selection bogus 1} {bad option "bogus": must be anchor, clear, includes, or set} {TCL LOOKUP INDEX option bogus}
        error {listbox .sl4; .sl4 selection set} {wrong # args: should be ".sl4 selection option index ?index?"} {TCL WRONGARGS}
    }

    subcommand size {
        synopsis {PATHNAME size}
        summary {Gives the count of the items.}
        description {
            Gives the count of the items of the listbox.
        }
        returns {An integer.}
        see {{listbox index}}
        example {
            listbox .sz
            .sz insert end a b c
            .sz size
        } 3
        error {listbox .sz2; .sz2 size x} {wrong # args: should be ".sz2 size"} {TCL WRONGARGS}
    }

    subcommand xview {
        synopsis {PATHNAME xview}
        synopsis {PATHNAME xview INDEX}
        synopsis {PATHNAME xview moveto FRACTION}
        synopsis {PATHNAME xview scroll N WHAT}
        summary {Reads or changes the horizontal view of items wider than the listbox.}
        description {
            With no argument, gives two fractions: the first and the last visible part of the width of the longest item, from 0 to 1. With a number, shows the text from that count of characters. `moveto` shows the items from FRACTION of the width. `scroll` moves the view by N `units` (characters), N `pages` (widths of the listbox), or N `pixels`.
        }
        returns {Two fractions with no argument, else an empty string.}
        see {{listbox yview}}
        example {
            listbox .xv
            .xv insert end a
            pack .xv
            update
            .xv xview
        } {0.0 1.0}
        error {listbox .xv2; .xv2 xview scroll 1 bogus} {bad argument "bogus": must be units or pages} {TK VALUE SCROLL_UNITS} -tcl 8.6
        error {listbox .xv2; .xv2 xview scroll 1 bogus} {bad argument "bogus": must be pages or units} {TK VALUE SCROLL_UNITS} -tcl 9.1
    }

    subcommand yview {
        synopsis {PATHNAME yview}
        synopsis {PATHNAME yview INDEX}
        synopsis {PATHNAME yview moveto FRACTION}
        synopsis {PATHNAME yview scroll N WHAT}
        summary {Reads or changes the vertical view of the items.}
        description {
            With no argument, gives two fractions: the first and the last visible part of the list, from 0 to 1. With INDEX, shows that item at the top. `moveto` shows the list from FRACTION. `scroll` moves the view by N `units` (items), N `pages` (heights of the listbox), or N `pixels`, as a trackpad does. A scrollbar calls these forms with its `-command`.
        }
        returns {Two fractions with no argument, else an empty string.}
        see {{listbox see} {listbox xview}}
        example {
            listbox .yv -height 4
            pack .yv
            .yv insert end a b c d e f g h
            update
            .yv yview
        } {0.0 0.5}
        example {
            listbox .yv2 -height 4
            pack .yv2
            .yv2 insert end a b c d e f g h
            update
            .yv2 yview moveto 0.5
            .yv2 yview
        } {0.5 1.0}
        error {listbox .yv3; .yv3 yview bogus} {bad listbox index "bogus": must be active, anchor, end, @x,y, or a number} {TK VALUE LISTBOX_INDEX} -tcl 8.6
        error {listbox .yv3; .yv3 yview bogus} {bad listbox index "bogus": must be active, anchor, end, @x,y, or an index} {TK VALUE LISTBOX_INDEX} -tcl 9.1
    }

    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the listbox.}
        description {
            Gives the value of OPTION, with its full name or a short form such as `-bg`.
        }
        returns {The value of the option.}
        see {{listbox configure}}
        example {
            listbox .cg -height 5
            .cg cget -height
        } 5
        error {listbox .cg2; .cg2 cget -foo} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
        error {listbox .cg3; .cg3 cget} {wrong # args: should be ".cg3 cget option"} {TCL WRONGARGS}
    }

    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure -all}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the listbox.}
        description {
            With no argument, gives a list with an entry for each option of Tk, in the order of Tk. `-all` gives the options of ztk too: `-emptytext`. With one OPTION, gives its entry, also for an option of ztk: the option, its database name, its database class, the default, and the value. A short form such as `-bd` has the entry `{-bd -borderwidth}`.

            With pairs of options and values, sets each option in order and gives an empty string. A bad value stops at that option with an error.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{listbox cget}}
        example {
            listbox .cf -height 5
            .cf configure -height
        } {-height height Height 10 5}
        example {
            listbox .cf2
            llength [.cf2 configure]
        } 28 -tcl 8.6
        example {
            listbox .cf9
            llength [.cf9 configure]
        } 30 -tcl 9.1
        example {
            listbox .cfa
            llength [.cfa configure -all]
        } 29 -tcl 8.6
        example {
            listbox .cfb
            llength [.cfb configure -all]
        } 31 -tcl 9.1
        error {listbox .cf3; .cf3 configure -relief flat -cursor} {value for "-cursor" missing} {TK VALUE_MISSING}
        error {listbox .cf4; .cf4 configure -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    }
}
