# The widget reference: ttk::treeview. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command ttk::treeview {
    area ttk
    kind widget
    since 1.0.0-beta.1
    synopsis {ttk::treeview PATHNAME ?OPTION VALUE ...?}
    summary {Makes a themed tree view: a list of items in a tree, with columns of values and a row of headings.}
    description {
        Makes a themed tree view with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. Each item has an ID, a `-text` in the tree column `#0`, a list of `-values` for the data columns, and child items. An item with children opens and closes with a click on its indicator.

        The root item has the ID `{}`. `insert` adds an item and gives its ID. A column is named by its ID from `-columns`, by `#N` for the display column N, or by `#0` for the tree column. Tags give items a look with `tag configure` and bindings with `tag bind`.

        The tree view sends the virtual event `<<TreeviewSelect>>` when the selection changes, and `<<TreeviewOpen>>` and `<<TreeviewClose>>` when the user opens or closes an item. The parent of PATHNAME must exist, and PATHNAME must not. The class of the tree view is `Treeview`.

        The style options `-rowheight` and `-indent` of the style of the widget set the height of a row and the indent of a level. A `-rowheight` under 1 gives 1.
    }
    returns {PATHNAME.}
    difference {`-cursor` accepts each value with no check. Tk 8.6.16 gives an error for a cursor name that does not exist.}
    difference {The errors of `state`, `instate`, `identify`, and of an unknown widget command have the error code `NONE`. Tk 8.6.16 gives a code such as `TTK VALUE STATE` or `TCL LOOKUP INDEX`. The error of `-underline` has the code `TCL VALUE NUMBER`, where Tk 8.6.16 gives `TCL VALUE INTEGER`.}
    difference {The states `active` and `hover` are one flag, so `state active` turns on both.}
    difference {The errors of the widget commands, such as an item that does not exist or a bad column, have the error code `NONE`. Tk 8.6.16 gives a code such as `TTK TREE ITEM` or `TCL WRONGARGS`.}
    difference {Some messages of a wrong count of arguments differ from Tk 8.6.16, such as those of `column`, `heading`, `item`, `tag`, `exists`, and `drag`. `drop` accepts arguments and makes no change.}
    difference {`identify X Y`, with no component, gives `item ID column COLUMN` or `heading COLUMN`. Tk 8.6.16 gives the element in place of the column.}
    difference {`-emptytext` is an addition of ztk. Tk 8.6.16 does not have it.}
    difference {`-padding 10` adds 36 pixels to the requested width. Tk 8.6.16 adds 20 pixels.}
    difference {Before the tree view is on the screen, `xview` gives `0.0 0.0`. Tk 8.6.16 gives `0.0 1.0`.}
    difference {A row has the height of the theme, so `-height` gives a taller widget than in Tk 8.6.16.}
    see {ttk::scrollbar ttk::notebook {ttk::treeview insert} {ttk::treeview item} {ttk::treeview selection}}
    example {
        ttk::treeview .files -columns {size}
        .files heading #0 -text Name
        .files heading size -text Size
        .files insert {} end -id docs -text docs -open 1
        .files insert docs end -id readme -text README.md -values {2048}
        list [.files children docs] [.files set readme size]
    } {readme 2048}
    example {winfo class [ttk::treeview .tree]} Treeview
    error {ttk::treeview .x -text a} {unknown option "-text"} {TK LOOKUP OPTION -text}
    error {
        ttk::treeview .twice
        ttk::treeview .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {ttk::treeview .no.t} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {ttk::treeview} {wrong # args: should be "ttk::treeview pathName ?-option value ...?"} {TCL WRONGARGS}
    option -class {
        value CLASS
        type {class name}
        default {}
        summary {The class of the widget for the option database and for the bindings, set only at creation.}
        description {
            The class name replaces the class of the style, such as `Treeview`, in `winfo class` and in the bind tags of the widget. Give it in the call that makes the widget. A later `configure` of the option gives an error.
        }
        example {
            ttk::treeview .ttvcl -class Fancy
            winfo class .ttvcl
        } Fancy
        example {
            ttk::treeview .ttvcl3
            winfo class .ttvcl3
        } Treeview
        error {
            ttk::treeview .ttvcl2
            .ttvcl2 configure -class Other
        } {attempt to change read-only option} NONE
    }
    option -columns {
        look {{} size} -with {-height 4}
        value LIST
        type {list of column IDs}
        default {}
        dbname columns
        dbclass Columns
        summary {The IDs of the data columns.}
        description {
            Each element is the ID of one data column, in the order of the `-values` of an item. The tree column `#0` is not in the list. A new list of columns resets `-displaycolumns` to `#all`.
        }
        noerrors {Each list is a valid list of IDs.}
        example {
            ttk::treeview .ttvco -columns {size date}
            .ttvco insert {} end -id f -values {10 today}
            .ttvco set f date
        } today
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
            ttk::treeview .ttvcu -cursor hand2
            .ttvcu cget -cursor
        } hand2
    }
    option -displaycolumns {
        value LIST
        type {list of columns}
        default {#all}
        dbname displayColumns
        dbclass DisplayColumns
        summary {The data columns to show, and their order.}
        description {
            A list of column IDs or indexes in the order to show them, or `#all` for each column of `-columns` in its order. A column that is not in the list keeps its values and does not show.
        }
        example {
            ttk::treeview .ttvdc -columns {a b c} -displaycolumns {c a}
            .ttvdc cget -displaycolumns
        } {c a}
        error {ttk::treeview .ttvdc2 -columns {a b} -displaycolumns {zz}} {Invalid column index zz} {TTK TREE COLUMN} -tcl 8.6
        error {ttk::treeview .ttvdc2 -columns {a b} -displaycolumns {zz}} {Invalid column index "zz"} {TTK TREE COLUMN} -tcl 9.1
    }
    option -emptytext {
        value TEXT
        type string
        default {}
        dbname emptyText
        dbclass EmptyText
        summary {A text that the tree view shows while it has no items.}
        description {The text shows in the area of the rows while the root item has no children.}
        noerrors {Each string is a valid text.}
        example {
            ttk::treeview .ttvet -emptytext "No files"
            .ttvet cget -emptytext
        } {No files}
    }
    option -headingheight {
        value PIXELS
        type pixels
        default 0
        dbname headingHeight
        dbclass Height
        summary {The height of the row of headings, or 0 for the height of the theme.}
        description {A value above 0 sets the height of the row of headings in pixels. With Tcl 9.1, a `-headingheight` above 0 of the style comes next, and `cget` gives the height of the last layout, also when the font and the padding of the style set it.}
        error {ttk::treeview .ttvhh2 -headingheight x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {ttk::treeview .ttvhh2 -headingheight x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
        example {
            ttk::treeview .ttvhh -headingheight 30
            .ttvhh cget -headingheight
        } 30
    }
    option -height {
        look {2 4} -with {-columns size}
        value ROWS
        type integer
        default 10
        dbname height
        dbclass Height
        summary {The count of rows that the tree view asks room for.}
        description {The requested height is this count of rows, with the row of headings. A geometry manager can give the tree view another height.}
        example {
            ttk::treeview .ttvhe -height 5
            ttk::treeview .ttvhe2 -height 10
            expr {[winfo reqheight .ttvhe2] > [winfo reqheight .ttvhe]}
        } 1
        error {ttk::treeview .ttvhe3 -height x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {ttk::treeview .ttvhe3 -height x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -padding {
        look {{} 4 16} -with {-height 4 -columns size}
        value PADDING
        type {list of distances}
        default {}
        dbname padding
        dbclass Pad
        summary {The space between the border and the rows.}
        description {
            A list of 1 to 4 distances: left, top, right, and bottom. A missing third value is the first, and a missing fourth value is the second. An empty value uses the padding of the style.
        }
        noerrors {ztk stores each value at `configure`, as Tk 8.6.16 does.}
        example {
            ttk::treeview .ttvpa
            ttk::treeview .ttvpa2 -padding 10
            expr {[winfo reqwidth .ttvpa2] > [winfo reqwidth .ttvpa]}
        } 1
    }
    option -rowheight {
        value PIXELS
        type pixels
        default 0
        dbname rowHeight
        dbclass Height
        summary {The height of each row, or 0 for the height of the style.}
        description {A value above 0 sets the height of each row in pixels, in place of the `-rowheight` of the style. With Tcl 9.1, a `-rowheight` of 0 in the style gives the height of the font and the padding, the `-padding` of the style Cell can make a row higher, and `cget` gives the height of the last layout.}
        error {ttk::treeview .ttvrh2 -rowheight x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {ttk::treeview .ttvrh2 -rowheight x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
        example {
            ttk::treeview .ttvrh -rowheight 40
            .ttvrh cget -rowheight
        } 40
    }
    option -selectmode {
        value MODE
        type mode
        default extended
        dbname selectMode
        dbclass SelectMode
        summary {How the user can select items with the pointer and the keys.}
        description {The mode limits the selection of the user. The `selection` command of a script can select each item in each mode.}
        choice extended {The user can select more than one item, with Shift and Control.}
        choice browse {The user can select one item at a time.}
        choice none {The user cannot change the selection.}
        choice single {The user can select one item at a time, as with `browse`.} -tcl 9.1
        choice multiple {The user can select more than one item, as with `extended`.} -tcl 9.1
        example {
            ttk::treeview .ttvsm -selectmode browse
            .ttvsm cget -selectmode
        } browse
        error {ttk::treeview .ttvsm2 -selectmode bogus} {bad selectmode "bogus": must be none, browse, or extended} {TCL LOOKUP INDEX selectmode bogus} -tcl 8.6
        error {ttk::treeview .ttvsm2 -selectmode bogus} {bad selectmode "bogus": must be none, single, browse, extended, or multiple} {TCL LOOKUP INDEX selectmode bogus} -tcl 9.1
    }
    option -selecttype {
        value TYPE
        type word
        default item
        dbname selectType
        dbclass SelectType
        summary {Whether the user selects items or cells.}
        description {`item` selects whole items. `cell` selects cells.}
        error {ttk::treeview .ttvst2 -selecttype x} {bad selecttype "x": must be item or cell} {TCL LOOKUP INDEX selecttype x}
        example {
            ttk::treeview .ttvst -selecttype cell
            .ttvst cget -selecttype
        } cell
    }
    option -striped {
        value BOOLEAN
        type boolean
        default 0
        dbname striped
        dbclass Striped
        summary {Whether rows have stripes of two colors.}
        description {A true value asks for the stripes of the style.}
        error {ttk::treeview .ttvsp2 -striped x} {expected boolean value but got "x"} {TCL VALUE NUMBER}
        example {
            ttk::treeview .ttvsp -striped 1
            .ttvsp cget -striped
        } 1
    }
    option -show {
        look {{tree headings} tree headings} -with {-height 4 -columns size}
        value LIST
        type {list of parts}
        default {tree headings}
        dbname show
        dbclass Show
        summary {The parts that the tree view shows: `tree`, `headings`, or both.}
        description {
            `tree` shows the tree column `#0`, with the text and the indicator of each item. `headings` shows the row of headings. An empty list shows only the data columns and no headings, such as for a table.
        }
        example {
            ttk::treeview .ttvsh -show headings
            .ttvsh cget -show
        } headings
        error {ttk::treeview .ttvsh2 -show bogus} {bad value "bogus": must be tree or headings} {TCL LOOKUP INDEX value bogus}
    }
    option -style {
        value STYLE
        type {style name}
        default {}
        dbname style
        dbclass Style
        summary {The style of the widget, such as `Treeview` or a style of the script such as `Accent.Treeview`.}
        description {
            An empty value uses the style `Treeview`. A style name of the script ends with the name of the base style, such as `Accent.Treeview`, and `ttk::style configure` and `ttk::style map` give it its options. A style with no settings looks like its base style.
        }
        noerrors {ztk stores each value of the option with no check, as Tk 8.6.16 does at creation.}
        example {
            ttk::style configure Accent.Treeview -foreground white
            ttk::treeview .ttvsy -style Accent.Treeview
            .ttvsy cget -style
        } Accent.Treeview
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
            ttk::treeview .ttvtf -takefocus 0
            .ttvtf cget -takefocus
        } 0
    }
    option -titlecolumns {
        value COUNT
        type int
        default 0
        dbname titlecolumns
        dbclass Titlecolumns
        summary {The count of columns, from the tree column, that do not scroll in x.}
        description {A count below 0 is an error.}
        error {ttk::treeview .ttvtc2 -titlecolumns -1} {"#-1" is out of range} {TTK TREE TITLECOLUMNS}
        example {
            ttk::treeview .ttvtc -titlecolumns 1
            .ttvtc cget -titlecolumns
        } 1
    }
    option -titleitems {
        value COUNT
        type int
        default 0
        dbname titleitems
        dbclass Titleitems
        summary {The count of top items that do not scroll in y.}
        description {A count below 0 is an error.}
        error {ttk::treeview .ttvti2 -titleitems -1} {"-1" is out of range} {TTK TREE TITLEITEMS}
        example {
            ttk::treeview .ttvti -titleitems 2
            .ttvti cget -titleitems
        } 2
    }
    option -xscrollcommand {
        value PREFIX
        type script
        default {}
        dbname xScrollCommand
        dbclass ScrollCommand
        summary {The command prefix that the tree view calls when its horizontal view changes, for a scrollbar.}
        description {The tree view calls the prefix with two fractions appended: the start and the end of the visible part. Give it the `set` command of a horizontal scrollbar.}
        noerrors {Each string is a valid prefix.}
        example {
            ttk::treeview .ttvxs -xscrollcommand {lappend ::ttvx}
            pack .ttvxs
            update
            lrange $::ttvx end-1 end
        } {0.0 1.0}
    }
    option -yscrollcommand {
        value PREFIX
        type script
        default {}
        dbname yScrollCommand
        dbclass ScrollCommand
        summary {The command prefix that the tree view calls when its vertical view changes, for a scrollbar.}
        description {The tree view calls the prefix with two fractions appended: the start and the end of the visible part of the rows. Give it the `set` command of a vertical scrollbar.}
        noerrors {Each string is a valid prefix.}
        example {
            ttk::treeview .ttvys -height 5 -yscrollcommand {lappend ::ttvy}
            for {set i 0} {$i < 20} {incr i} {.ttvys insert {} end}
            pack .ttvys
            update
            lassign [lrange $::ttvy end-1 end] first last
            expr {$last < 1}
        } 1
    }

    subcommand insert {
        synopsis {PATHNAME insert PARENT INDEX ?-id ID? ?OPTION VALUE ...?}
        summary {Adds a new item and gives its ID.}
        description {
            Adds an item as a child of PARENT, `{}` for the root, before the child at INDEX, a number or `end`. With `-id`, the item has that ID, else the tree view makes a new ID such as `I001`. The other options are the item options of `item`.
        }
        returns {The ID of the new item.}
        see {{ttk::treeview item} {ttk::treeview delete}}
        example {
            ttk::treeview .ttvin
            .ttvin insert {} end -id a -text A
            .ttvin insert {} 0 -text B
            .ttvin children {}
        } {I001 a}
        example {
            ttk::treeview .ttvin9
            .ttvin9 insert {} end -id a
            .ttvin9 insert before a -id b
            .ttvin9 insert after a -id c
            .ttvin9 children {}
        } {b a c} -tcl 9.1 -note {With `--tcl 9.1`, `before ITEM` and `after ITEM` put the new item next to ITEM, as in Tk 9.1.}
        error {ttk::treeview .ttvin2; .ttvin2 insert {} end -id a; .ttvin2 insert {} end -id a} {Item a already exists} NONE
        error {ttk::treeview .ttvin3; .ttvin3 insert nosuch end} {Item nosuch not found} {TTK TREE ITEM}
        option -id {
            type {string}
            summary {Sets the ID of the new item.}
        }
    }
    subcommand item {
        synopsis {PATHNAME item ITEM}
        synopsis {PATHNAME item ITEM OPTION}
        synopsis {PATHNAME item ITEM OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of an item.}
        description {
            With no OPTION, gives a list of each item option and its value. With one OPTION, gives its value. With pairs, sets the options. The item options are these.

            - `-text`: the text in the tree column.
            - `-image`: an image before the text.
            - `-values`: the list of the values of the data columns, in the order of `-columns`.
            - `-open`: a boolean, true when the children of the item show.
            - `-tags`: the list of the tags of the item.
        }
        returns {A list of options and values, a value, or an empty string.}
        see {{ttk::treeview insert} {ttk::treeview set} {ttk::treeview tag}}
        example {
            ttk::treeview .ttvit -columns {size}
            .ttvit insert {} end -id a -text A -values {1}
            .ttvit item a
        } {-text A -image {} -values 1 -open 0 -tags {}} -tcl 8.6
        example {
            ttk::treeview .ttvit2
            .ttvit2 insert {} end -id a
            .ttvit2 item a -open 1
            .ttvit2 item a -open
        } 1
        error {ttk::treeview .ttvit3; .ttvit3 insert {} end -id a; .ttvit3 item a -bogus} {unknown option "-bogus"} NONE
        error {ttk::treeview .ttvit4; .ttvit4 insert {} end -id a; .ttvit4 item a -open x} {expected boolean value but got "x"} {TCL VALUE NUMBER}
        example {
            ttk::treeview .ttvit9
            .ttvit9 insert {} end -id a
            .ttvit9 item a
        } {-text {} -height 1 -hidden 0 -id a -image {} -imageanchor {} -values {} -open 0 -tags {} state {}} -tcl 9.1 -note {With `--tcl 9.1` an item also has `-height`, `-hidden`, `-id`, `-imageanchor`, and `state`, as in Tk 9.1. ztk keeps `-height` and `-imageanchor` and does not draw them.}
        error {ttk::treeview .ttvit10; .ttvit10 insert {} end -id a; .ttvit10 item a -height 0} {Invalid item height 0} NONE -tcl 9.1
    }
    subcommand set {
        synopsis {PATHNAME set ITEM ?COLUMN? ?VALUE? ?COLUMN VALUE ...?}
        summary {Gives or sets the values of an item in the data columns.}
        description {
            With no COLUMN, gives a dict of each column ID and its value. With COLUMN, gives the value of that column. With VALUE, sets it. The tree column `#0` has no value: use `item ITEM -text`.

            With `--tcl 9.1`, as in Tk 9.1, the tree column `#0` is the `-text` of the item, the dict has each column with an empty value for a missing one, and one call sets more than one column.
        }
        returns {A dict, a value, or an empty string.}
        see {{ttk::treeview item}}
        example {
            ttk::treeview .ttvse -columns {size date}
            .ttvse insert {} end -id a -values {1 2}
            .ttvse set a size 5
            .ttvse set a
        } {size 5 date 2} -tcl 8.6
        error {ttk::treeview .ttvse2 -columns {a}; .ttvse2 insert {} end -id x; .ttvse2 set x nocol} {Invalid column index nocol} {TTK TREE COLUMN} -tcl 8.6
        error {ttk::treeview .ttvse2 -columns {a}; .ttvse2 insert {} end -id x; .ttvse2 set x nocol} {Invalid column index "nocol"} {TTK TREE COLUMN} -tcl 9.1
        error {ttk::treeview .ttvse3 -columns {a}; .ttvse3 insert {} end -id x; .ttvse3 set x #0} {Display column #0 cannot be set} NONE -tcl 8.6
        example {
            ttk::treeview .ttvse4 -columns {size date}
            .ttvse4 insert {} end -id a -text A -values {1}
            .ttvse4 set a #0 B size 2
            .ttvse4 set a
        } {{#0} B size 2 date {}} -tcl 9.1
    }
    subcommand children {
        synopsis {PATHNAME children ITEM ?NEWCHILDREN?}
        summary {Gives or replaces the children of an item.}
        description {
            With no NEWCHILDREN, gives the IDs of the children of ITEM in their order. With NEWCHILDREN, a list of IDs, makes them the children of ITEM in that order. The old children that are not in the list are detached, and stay in the tree view.
        }
        returns {A list of IDs, or an empty string.}
        see {{ttk::treeview parent} {ttk::treeview move}}
        example {
            ttk::treeview .ttvch
            .ttvch insert {} end -id a
            .ttvch insert a end -id a1
            .ttvch insert a end -id a2
            .ttvch children a
        } {a1 a2}
        example {
            .ttvch children a {a2 a1}
            .ttvch children a
        } {a2 a1}
        error {ttk::treeview .ttvch2; .ttvch2 children nosuch} {Item nosuch not found} {TTK TREE ITEM}
    }
    subcommand parent {
        synopsis {PATHNAME parent ITEM}
        summary {Gives the parent of an item.}
        description {Gives the ID of the parent, or an empty string for an item at the top level.}
        returns {An ID, or an empty string.}
        see {{ttk::treeview children}}
        example {
            ttk::treeview .ttvpr
            .ttvpr insert {} end -id a
            .ttvpr insert a end -id a1
            list [.ttvpr parent a1] [.ttvpr parent a]
        } {a {}}
        error {ttk::treeview .ttvpr2; .ttvpr2 parent nosuch} {Item nosuch not found} {TTK TREE ITEM}
    }
    subcommand next {
        synopsis {PATHNAME next ITEM}
        summary {Gives the next sibling of an item.}
        description {Gives the ID of the next child of the same parent, or an empty string for the last child.}
        returns {An ID, or an empty string.}
        see {{ttk::treeview prev}}
        example {
            ttk::treeview .ttvne
            .ttvne insert {} end -id a
            .ttvne insert {} end -id b
            list [.ttvne next a] [.ttvne next b]
        } {b {}}
        error {ttk::treeview .ttvne2; .ttvne2 next nosuch} {Item nosuch not found} {TTK TREE ITEM}
    }
    subcommand prev {
        synopsis {PATHNAME prev ITEM}
        summary {Gives the previous sibling of an item.}
        description {Gives the ID of the previous child of the same parent, or an empty string for the first child.}
        returns {An ID, or an empty string.}
        see {{ttk::treeview next}}
        example {
            ttk::treeview .ttvpv
            .ttvpv insert {} end -id a
            .ttvpv insert {} end -id b
            list [.ttvpv prev b] [.ttvpv prev a]
        } {a {}}
        error {ttk::treeview .ttvpv2; .ttvpv2 prev nosuch} {Item nosuch not found} {TTK TREE ITEM}
    }
    subcommand index {
        synopsis {PATHNAME index ITEM}
        summary {Gives the place of an item in the children of its parent.}
        description {Gives the index from 0 of ITEM in the list of children of its parent.}
        returns {An integer.}
        see {{ttk::treeview children}}
        example {
            ttk::treeview .ttvix
            .ttvix insert {} end -id a
            .ttvix insert {} end -id b
            .ttvix index b
        } 1
        error {ttk::treeview .ttvix2; .ttvix2 index nosuch} {Item nosuch not found} {TTK TREE ITEM}
        example {
            ttk::treeview .ttvix3
            .ttvix3 insert {} end -id a
            .ttvix3 insert {} end -id b
            list [.ttvix3 index {} last] [.ttvix3 index {} end] [.ttvix3 index {} 1+4] [.ttvix3 index {} -1]
        } {1 2 5 {}} -tcl 9.1 -note {With `--tcl 9.1`, `index ITEM INDEX` gives the number of an index of Tk 9.1 in the children of ITEM, or an empty string below 0 or past `end`.}
    }
    subcommand exists {
        synopsis {PATHNAME exists ITEM}
        summary {Tests whether an item exists.}
        description {Gives 1 when the tree view has an item with the ID ITEM, also a detached item, else 0.}
        returns {1 or 0.}
        see {{ttk::treeview insert}}
        example {
            ttk::treeview .ttvex
            .ttvex insert {} end -id a
            list [.ttvex exists a] [.ttvex exists zz]
        } {1 0}
        error {ttk::treeview .ttvex2; .ttvex2 exists} {wrong # args: should be ".ttvex2 exists itemid"} {TCL WRONGARGS} -tcl 8.6
        error {ttk::treeview .ttvex2; .ttvex2 exists} {wrong # args: should be ".ttvex2 exists item"} {TCL WRONGARGS} -tcl 9.1
    }
    subcommand move {
        synopsis {PATHNAME move ITEM PARENT INDEX}
        summary {Moves an item to a new parent or a new place.}
        description {
            Makes ITEM a child of PARENT before the child at INDEX, a number or `end`. The children of ITEM move with it. A detached item comes back into the tree.
        }
        returns {An empty string.}
        see {{ttk::treeview detach} {ttk::treeview children}}
        example {
            ttk::treeview .ttvmo
            foreach id {a b c} {.ttvmo insert {} end -id $id}
            .ttvmo move c {} 0
            .ttvmo children {}
        } {c a b}
        example {
            ttk::treeview .ttvmo9
            foreach x {a b c} {.ttvmo9 insert {} end -id $x}
            .ttvmo9 move c before a
            .ttvmo9 children {}
        } {c a b} -tcl 9.1
        error {ttk::treeview .ttvmo2; .ttvmo2 insert {} end -id a; .ttvmo2 move a nosuch 0} {Item nosuch not found} {TTK TREE ITEM}
    }
    subcommand detach {
        synopsis {PATHNAME detach ITEMLIST}
        summary {Takes items out of the tree and keeps them.}
        description {
            Removes each item of ITEMLIST from the list of children of its parent. A detached item and its children stay in the tree view: `exists` gives 1, and `move` puts it back.
        }
        returns {An empty string.}
        see {{ttk::treeview move} {ttk::treeview delete}}
        example {
            ttk::treeview .ttvdt
            foreach id {a b} {.ttvdt insert {} end -id $id}
            .ttvdt detach a
            list [.ttvdt children {}] [.ttvdt exists a]
        } {b 1}
        error {ttk::treeview .ttvdt2; .ttvdt2 detach nosuch} {Item nosuch not found} {TTK TREE ITEM}
    }
    subcommand delete {
        synopsis {PATHNAME delete ITEMLIST}
        summary {Deletes items and their children.}
        description {Deletes each item of ITEMLIST and each of its children. The root item `{}` cannot go, and a `delete {}` makes no change.}
        returns {An empty string.}
        see {{ttk::treeview detach}}
        example {
            ttk::treeview .ttvde
            .ttvde insert {} end -id a
            .ttvde insert a end -id a1
            .ttvde delete a
            list [.ttvde exists a] [.ttvde exists a1]
        } {0 0}
        error {ttk::treeview .ttvde2; .ttvde2 delete nosuch} {Item nosuch not found} {TTK TREE ITEM}
    }
    subcommand focus {
        synopsis {PATHNAME focus ?ITEM?}
        summary {Gives or sets the focus item.}
        description {
            The focus item is the item of the keyboard: the arrow keys move it, and a key event of a tag goes to it. With no ITEM, gives the focus item, or an empty string. With ITEM, makes it the focus item.
        }
        returns {An ID, or an empty string.}
        see {{ttk::treeview selection}}
        example {
            ttk::treeview .ttvfo
            .ttvfo insert {} end -id a
            .ttvfo focus a
            .ttvfo focus
        } a
        error {ttk::treeview .ttvfo2; .ttvfo2 focus nosuch} {Item nosuch not found} {TTK TREE ITEM}
    }
    subcommand selection {
        synopsis {PATHNAME selection}
        synopsis {PATHNAME selection set|add|remove|toggle ITEMLIST}
        summary {Gives or changes the selected items.}
        description {
            With no argument, gives the IDs of the selected items in the order of the tree. `set` selects the items of ITEMLIST and no other item. `add` selects them too, `remove` clears them, and `toggle` changes each one. A change sends `<<TreeviewSelect>>` as an idle callback.
        }
        returns {A list of IDs, or an empty string.}
        see {{ttk::treeview focus}}
        example {
            ttk::treeview .ttvsl
            foreach id {a b c} {.ttvsl insert {} end -id $id}
            .ttvsl selection set {c a}
            .ttvsl selection toggle {a b}
            .ttvsl selection
        } {b c}
        example {
            ttk::treeview .ttvsl2
            .ttvsl2 insert {} end -id a
            update
            bind .ttvsl2 <<TreeviewSelect>> {set ::ttvsel [%W selection]}
            .ttvsl2 selection set a
            update
            set ::ttvsel
        } a
        error {ttk::treeview .ttvsl3; .ttvsl3 selection set nosuch} {Item nosuch not found} {TTK TREE ITEM}
        example {
            ttk::treeview .ttvsl4
            foreach id {a b c d} {.ttvsl4 insert {} end -id $id}
            .ttvsl4 selection set b d
            list [.ttvsl4 selection] [.ttvsl4 selection size] [.ttvsl4 selection has {b c}] [.ttvsl4 selection present]
        } {{b c d} 3 1 1} -tcl 9.1 -note {With `--tcl 9.1`, as in Tk 9.1, `add`, `remove`, `set`, and `toggle` also take `?-hidden|-nohidden? ?-recurse|-norecurse? FIRST LAST` for the items of `range`, with the hidden items by default. `anchor ?ITEM?`, `has ITEMS`, `includes ITEMS`, `present`, and `size` are new, and each command that changes the selection sends one `<<TreeviewSelect>>` at the tail of the event queue.}
        error {ttk::treeview .ttvsl5; .ttvsl5 selection bogus} {bad operation "bogus": must be add, anchor, has, includes, present, remove, set, size, or toggle} {TCL LOOKUP INDEX operation bogus} -tcl 9.1
        error {ttk::treeview .ttvsl6; .ttvsl6 insert {} end -id a; .ttvsl6 selection set {} a} {cannot select root item} NONE -tcl 9.1
    }
    subcommand cellselection {
        tcl 9.1
        synopsis {PATHNAME cellselection}
        synopsis {PATHNAME cellselection add|remove|set|toggle CELLS}
        synopsis {PATHNAME cellselection add|remove|set|toggle ?-hidden|-nohidden? ?-recurse|-norecurse? FIRST LAST}
        synopsis {PATHNAME cellselection anchor|has|includes|present|size ?CELLS?}
        summary {Gives or changes the selected cells.}
        description {
            A cell is a list of an item ID and a column, such as `{a size}` or `{a #0}`. CELLS is a list of cells, or one cell. The cell selection is apart from the item selection.

            With no argument, gives the selected cells in the order of the tree, and in an item the tree column first. `set`, `add`, `remove`, and `toggle` change the cells of CELLS, or of the rectangle from the cell FIRST to the cell LAST: the rows of `range` and the shown columns between the two columns. `anchor` gives or sets the anchor cell, `has` and `includes` give 1 when each cell of CELLS is selected, `present` gives 1 when a cell is selected, and `size` gives the count. A change of `-columns` clears the cell selection. Each command that changes it sends one `<<TreeviewSelect>>`.
        }
        returns {A list of cells, a cell, 1 or 0, a count, or an empty string.}
        see {{ttk::treeview selection} {ttk::treeview cellfocus}}
        example {
            ttk::treeview .ttvcs -columns {x y}
            foreach id {a b c} {.ttvcs insert {} end -id $id}
            .ttvcs cellselection set {a x} {b y}
            list [.ttvcs cellselection] [.ttvcs cellselection size] [.ttvcs cellselection has {b x}]
        } {{{a x} {a y} {b x} {b y}} 4 1}
        error {ttk::treeview .ttvcs2; .ttvcs2 cellselection add bogus} {Cell id must be a list of two elements} {TTK TREE CELL}
        error {ttk::treeview .ttvcs3 -columns {x y} -displaycolumns {x}; .ttvcs3 insert {} end -id a; .ttvcs3 cellselection set {a x} {a y}} {Cell id must be in a visible column} NONE
        option -hidden {
            type {flag}
            summary {Walks the hidden items and the children of a closed item too.}
        }
        option -nohidden {
            type {flag}
            summary {Skips the hidden items.}
        }
        option -recurse {
            type {flag}
            summary {Also walks the items under each open item.}
        }
        option -norecurse {
            type {flag}
            summary {Walks only the siblings.}
        }
    }
    subcommand cellfocus {
        tcl 9.1
        synopsis {PATHNAME cellfocus ?CELL?}
        summary {Gives or sets the focus cell.}
        description {With no CELL, gives the focus cell, or an empty string. With CELL, sets the focus cell, and an empty string clears it. While a cell has the focus, `focus` gives an empty string. A change sends `<<TreeviewFocus>>` with the cell as its data. `focus` clears the focus cell.}
        returns {A cell, or an empty string.}
        see {{ttk::treeview focus} {ttk::treeview cellselection}}
        example {
            ttk::treeview .ttvcf9 -columns {x}
            .ttvcf9 insert {} end -id a
            .ttvcf9 cellfocus {a #1}
            list [.ttvcf9 cellfocus] [.ttvcf9 focus]
        } {{a x} {}}
        error {ttk::treeview .ttvcf10; .ttvcf10 insert {} end -id a; .ttvcf10 detach a; .ttvcf10 cellfocus {a #0}} {detached item} NONE
    }
    subcommand search {
        tcl 9.1
        synopsis {PATHNAME search PARENT ?OPTION ...? PATTERN}
        summary {Finds the items or the cells whose values match a pattern.}
        description {Tests the cells of the children of PARENT, or of each item under PARENT with `-recurse`, in the order of the tree and in each item in the order of the shown columns. It skips a hidden item and, with `-recurse`, the items under a closed item, unless `-hidden` is given. `-exact` (the default), `-glob`, and `-regexp` pick the match; `-nocase` ignores the case, `-integer` and `-real` compare numbers, skip an empty cell, and fail on a cell that is not a number, and `-not` gives the cells that do not match. `-columns LIST` tests only those columns. `-start` and `-stop` give the first and the last item, or cell with `-cell`, of the search; `-backwards` goes up the tree, and `-wraparound` goes on at the other end. With `-all` it gives each item that matches, and with `-cell` each cell.}
        returns {The first item or cell that matches, a list with `-all`, or an empty string.}
        see {{ttk::treeview sort} {ttk::treeview cellselection}}
        example {
            ttk::treeview .ttvsr1 -columns {n}
            foreach {id t n} {a apple 3 b banana 5 c cherry 3} {.ttvsr1 insert {} end -id $id -text $t -values $n}
            list [.ttvsr1 search {} -glob b*] [.ttvsr1 search {} -all -columns n 3] [.ttvsr1 search {} -cell -columns n -integer 5]
        } {b {a c} {{b n}}}
        error {ttk::treeview .ttvsr2; .ttvsr2 search {} -columns x} {no column specified} NONE
        error {ttk::treeview .ttvsr3; .ttvsr3 search {} -integer x} {expected integer but got "x"} NONE -tcl 8.6
        error {ttk::treeview .ttvsr3; .ttvsr3 search {} -integer x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    subcommand sort {
        tcl 9.1
        synopsis {PATHNAME sort PARENT ?OPTION ...?}
        summary {Sorts the children of an item by the values of a column.}
        description {Sorts the children of PARENT by the values of the column of `-column`, by default the first shown column. The options `-ascii`, `-dictionary`, `-integer`, `-real`, `-nocase`, `-increasing`, `-decreasing`, and `-command` are those of `lsort`, and the sort keeps equal values in their order. `-ignoreempty` puts the items with an empty value first, or last with `-decreasing`. `-recurse` sorts the children of each item under PARENT too.}
        returns {An empty string.}
        see {{ttk::treeview search} {ttk::treeview move}}
        example {
            ttk::treeview .ttvso1 -columns {n}
            foreach {id n} {a 10 b 9 c {}} {.ttvso1 insert {} end -id $id -values [list $n]}
            .ttvso1 sort {} -column n -integer -ignoreempty
            .ttvso1 children {}
        } {c b a}
        error {ttk::treeview .ttvso2; .ttvso2 sort {} -column} {no column specified} NONE
    }
    subcommand see {
        synopsis {PATHNAME see ITEM}
        summary {Scrolls the tree view and opens the parents of an item so that the item shows.}
        description {Opens each parent of ITEM, and scrolls the rows so that ITEM is in the visible part.}
        returns {An empty string.}
        see {{ttk::treeview yview}}
        example {
            ttk::treeview .ttvsee -height 5
            for {set i 0} {$i < 30} {incr i} {.ttvsee insert {} end -id r$i}
            pack .ttvsee
            update
            .ttvsee see r29
            update
            expr {[lindex [.ttvsee yview] 0] > 0}
        } 1
        error {ttk::treeview .ttvsee2; .ttvsee2 see nosuch} {Item nosuch not found} {TTK TREE ITEM}
    }
    subcommand bbox {
        synopsis {PATHNAME bbox ITEM ?COLUMN?}
        summary {Gives the box of the row of an item, or of one cell.}
        description {
            The box is a list of 4 integers: the x and y in the widget, the width, and the height. With COLUMN, the box is the cell of that column. An item that does not show, such as a row out of the view or the child of a closed item, gives an empty string.
        }
        returns {A list of 4 integers, or an empty string.}
        see {{ttk::treeview identify}}
        example {
            ttk::treeview .ttvbb -columns {size} -height 5
            for {set i 0} {$i < 30} {incr i} {.ttvbb insert {} end -id r$i}
            pack .ttvbb
            update
            list [llength [.ttvbb bbox r0]] [llength [.ttvbb bbox r0 size]] [.ttvbb bbox r29]
        } {4 4 {}}
        error {ttk::treeview .ttvbb2; .ttvbb2 bbox nosuch} {Item nosuch not found} {TTK TREE ITEM}
    }
    subcommand identify {
        synopsis {PATHNAME identify region|item|column|row|element|cell X Y}
        synopsis {PATHNAME identify X Y}
        summary {Gives the part of the tree view at a point.}
        description {
            X and Y are pixels in the widget. The component word picks the answer.

            - `region`: `heading`, `separator` between two headings, `tree` in the tree column, `cell` in a data column, or `nothing`.
            - `item` and `row`: the ID of the item at the point.
            - `column`: the column at the point as `#N`.
            - `element`: the name of the element at the point, such as `Treeitem.indicator`.
            - `cell` (Tcl 9.1): the cell at the point as `{ITEM #N}`.

            With no component, gives `item ID column COLUMN` for a row, or `heading COLUMN` for a heading.
        }
        returns {A name, an ID, a column, or an empty string.}
        see {{ttk::treeview bbox}}
        example {
            ttk::treeview .ttvid
            .ttvid heading #0 -text Name
            .ttvid insert {} end -id a -text A
            pack .ttvid
            update
            list [.ttvid identify region 5 5] [.ttvid identify item 5 30] [.ttvid identify column 5 30]
        } {heading a #0}
        example {
            ttk::treeview .ttvid3 -columns {x}
            .ttvid3 insert {} end -id a -text A
            pack .ttvid3
            update
            .ttvid3 identify cell 5 30
        } {a #0} -tcl 9.1
        error {ttk::treeview .ttvid2; .ttvid2 identify bogus 5 5} {bad command "bogus": must be region, item, column, row, or element} {TCL LOOKUP INDEX command bogus} -tcl 8.6
        error {ttk::treeview .ttvid2; .ttvid2 identify bogus 5 5} {bad command "bogus": must be region, item, column, row, element, or cell} {TCL LOOKUP INDEX command bogus} -tcl 9.1
    }
    subcommand column {
        synopsis {PATHNAME column COLUMN}
        synopsis {PATHNAME column COLUMN OPTION}
        synopsis {PATHNAME column COLUMN OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of a column.}
        description {
            With no OPTION, gives a list of each column option and its value. With one OPTION, gives its value. With pairs, sets the options. The column options are these.

            - `-width`: the width in pixels.
            - `-minwidth`: the smallest width that a drag of the user or a stretch gives.
            - `-stretch`: a boolean, true when the column gets a share of the extra width of the widget.
            - `-anchor`: the place of the values in the cells, such as `w` or `e`.
            - `-id`: the ID of the column, read-only. With Tcl 9.1 the tree column has the ID `#0`.
            - `-separator` (Tcl 9.1): a boolean of Tk 9.1 for a separator after the column. ztk keeps the value and draws no separator. A negative `-width` or `-minwidth` comes back as it was set, and the column uses 0.
        }
        returns {A list of options and values, a value, or an empty string.}
        see {{ttk::treeview heading}}
        example {
            ttk::treeview .ttvcl -columns {size}
            .ttvcl column size -width 80 -anchor e
            .ttvcl column size
        } {-width 80 -minwidth 20 -stretch 1 -anchor e -id size} -tcl 8.6
        example {
            ttk::treeview .ttvcl -columns {size}
            .ttvcl column size -width 80 -anchor e
            .ttvcl column size
        } {-width 80 -minwidth 20 -stretch 1 -anchor e -id size -separator 0} -tcl 9.1
        example {
            ttk::treeview .ttvcl2 -columns {size}
            .ttvcl2 column #1 -id
        } size
        error {ttk::treeview .ttvcl3; .ttvcl3 column nocol} {Invalid column index nocol} {TTK TREE COLUMN} -tcl 8.6
        error {ttk::treeview .ttvcl3; .ttvcl3 column nocol} {Invalid column index "nocol"} {TTK TREE COLUMN} -tcl 9.1
        error {ttk::treeview .ttvcl5 -columns {a}; .ttvcl5 column 7} {Column index 7 out of bounds} {TTK TREE COLBOUND} -tcl 8.6
        error {ttk::treeview .ttvcl5 -columns {a}; .ttvcl5 column 7} {Column index "7" out of bounds} {TTK TREE COLBOUND} -tcl 9.1
        error {ttk::treeview .ttvcl4 -columns {a}; .ttvcl4 column a -anchor bogus} {bad anchor "bogus": must be n, ne, e, se, s, sw, w, nw, or center} {TCL LOOKUP INDEX anchor bogus}
    }
    subcommand heading {
        synopsis {PATHNAME heading COLUMN}
        synopsis {PATHNAME heading COLUMN OPTION}
        synopsis {PATHNAME heading COLUMN OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the heading of a column.}
        description {
            With no OPTION, gives a list of each heading option and its value. With one OPTION, gives its value. With pairs, sets the options. The heading options are these.

            - `-text`: the text of the heading.
            - `-image`: an image of the heading. With Tcl 9.1 any name is accepted.
            - `-anchor`: the place of the text in the heading.
            - `-command`: a script that runs at the global level when the user clicks the heading, such as to sort the rows.
            - `state`: the state words of the heading. With Tcl 9.1 each word must be a state name, with `!` before it or not.
        }
        returns {A list of options and values, a value, or an empty string.}
        see {{ttk::treeview column}}
        error {ttk::treeview .ttvhd9 -columns {size}; .ttvhd9 heading size state bogus} {Invalid state name bogus} NONE -tcl 9.1
        example {
            ttk::treeview .ttvhd -columns {size}
            .ttvhd heading size -text Size
            .ttvhd heading size -text
        } Size
        example {
            ttk::treeview .ttvhd2
            .ttvhd2 heading #0 -text Name -command {set ::ttvsorted 1}
            pack .ttvhd2
            update
            event generate .ttvhd2 <Button-1> -x 5 -y 5
            event generate .ttvhd2 <ButtonRelease-1> -x 5 -y 5
            update
            set ::ttvsorted
        } 1
        error {ttk::treeview .ttvhd3 -columns {a}; .ttvhd3 heading a -anchor bogus} {bad anchor "bogus": must be n, ne, e, se, s, sw, w, nw, or center} {TCL LOOKUP INDEX anchor bogus}
    }
    subcommand tag {
        synopsis {PATHNAME tag add TAG ITEMLIST}
        synopsis {PATHNAME tag remove TAG ?ITEMLIST?}
        synopsis {PATHNAME tag has TAG ?ITEM?}
        synopsis {PATHNAME tag names}
        synopsis {PATHNAME tag configure TAG ?OPTION? ?VALUE OPTION VALUE ...?}
        synopsis {PATHNAME tag bind TAG ?SEQUENCE? ?SCRIPT?}
        synopsis {PATHNAME tag delete TAG}
        synopsis {PATHNAME tag cell add TAG CELLLIST}
        synopsis {PATHNAME tag cell remove TAG ?CELLLIST?}
        synopsis {PATHNAME tag cell has TAG ?CELL?}
        summary {Adds, removes, and lists the tags of items and cells, and gives a tag a look and bindings.}
        description {
            `add` adds TAG to each item of ITEMLIST, and `remove` removes it from them, or from each item with no ITEMLIST. `has` gives the items with TAG, or with ITEM, 1 or 0. `names` gives each tag that an item or a `tag configure` uses.

            `configure` gives or sets the options of a tag: `-foreground`, `-background`, `-font`, `-image`, `-text`, and `-anchor`. An item with the tag has that look. `bind` binds SCRIPT to an event SEQUENCE on the items with the tag, as `bind` does for a widget. A pointer event goes to the item under the pointer, and a key event to the focus item.

            With Tcl 9.1, `delete` removes TAG from each item and cell and drops its options and bindings, and `cell add`, `cell remove`, and `cell has` do for cells what `add`, `remove`, and `has` do for items. A CELLLIST is one cell `{ITEM COLUMN}` or a list of cells. A tag of an item does not tag its cells. The options of a tag are `-image`, `-imageanchor`, `-background`, `-stripedbackground`, `-foreground`, `-font`, and `-padding`. `bind` also accepts `<Enter>` and `<Leave>`. They go to the tags of a cell when the pointer moves onto it or off it. A pointer event runs the bindings of the tags of the item, then those of the tags of the cell. The root item cannot get a tag.
        }
        returns {A list, a value, 1 or 0, or an empty string.}
        see {{ttk::treeview item}}
        example {
            ttk::treeview .ttvtg
            foreach id {a b} {.ttvtg insert {} end -id $id}
            .ttvtg tag add done {a b}
            .ttvtg tag remove done a
            list [.ttvtg tag has done] [.ttvtg tag has done a]
        } {b 0}
        example {
            ttk::treeview .ttvtg2
            .ttvtg2 tag configure warn -foreground red
            .ttvtg2 tag configure warn
        } {-text {} -image {} -anchor {} -background {} -foreground red -font {}} -tcl 8.6
        example {
            ttk::treeview .ttvtg2
            .ttvtg2 tag configure warn -foreground red
            .ttvtg2 tag configure warn
        } {-image {} -imageanchor {} -background {} -stripedbackground {} -foreground red -font {} -padding {}} -tcl 9.1
        example {
            ttk::treeview .ttvtg6 -columns {x y}
            .ttvtg6 insert {} end -id a
            .ttvtg6 tag cell add hot {{a x} {a #0}}
            .ttvtg6 tag cell remove hot {a x}
            set r [.ttvtg6 tag cell has hot]
            .ttvtg6 tag delete hot
            list $r [.ttvtg6 tag names]
        } {{{a #0}} {}} -tcl 9.1
        example {
            ttk::treeview .ttvtg3
            .ttvtg3 tag bind row <1> {set ::ttvclick 1}
            .ttvtg3 tag bind row
        } <Button-1>
        error {ttk::treeview .ttvtg4; .ttvtg4 tag bogus} {bad command "bogus": must be add, bind, configure, has, names, or remove} {TCL LOOKUP INDEX command bogus} -tcl 8.6
        error {ttk::treeview .ttvtg4; .ttvtg4 tag bogus} {bad command "bogus": must be add, bind, cell, configure, delete, has, names, or remove} {TCL LOOKUP INDEX command bogus} -tcl 9.1
        error {ttk::treeview .ttvtg7; .ttvtg7 tag add t {{}}} {cannot tag root item} NONE -tcl 9.1
        error {ttk::treeview .ttvtg5; .ttvtg5 tag configure t -bogus 1} {unknown option "-bogus"} NONE
    }
    subcommand drag {
        synopsis {PATHNAME drag COLUMN X}
        summary {Moves the right edge of a column to a pixel, as a drag of the separator of its heading does.}
        description {
            Sets the width of COLUMN so that its right edge is at the pixel X of the widget, at least `-minwidth`. The bindings of the tree view call it while the user drags a separator between two headings.
        }
        returns {An empty string.}
        see {{ttk::treeview column} {ttk::treeview drop}}
        example {
            ttk::treeview .ttvdr -columns {size}
            pack .ttvdr
            update
            .ttvdr drag #0 100
            expr {[.ttvdr column #0 -width] < 200}
        } 1
        error {ttk::treeview .ttvdr2; .ttvdr2 drag} {wrong # args: should be ".ttvdr2 drag column xposition"} {TCL WRONGARGS} -tcl 8.6
        error {ttk::treeview .ttvdr2; .ttvdr2 drag} {wrong # args: should be ".ttvdr2 drag column xposition"} {TCL WRONGARGS} -tcl 9.1
    }
    subcommand drop {
        synopsis {PATHNAME drop}
        summary {Ends a drag of a column separator.}
        description {The bindings of the tree view call it at the end of a drag. In ztk it makes no change.}
        returns {An empty string.}
        see {{ttk::treeview drag}}
        noerrors {ztk accepts each argument and makes no change.}
        example {
            ttk::treeview .ttvdp
            .ttvdp drop
        } {}
    }
    subcommand after {
        tcl 9.1
        synopsis {PATHNAME after ?-hidden? ?-norecurse? ITEM}
        summary {Gives the item of the next row.}
        description {Gives the ID of the item after ITEM in the order of the rows: its first child when it is open, else the next sibling of ITEM or of an ancestor. `-hidden` also walks the hidden items and the children of a closed item. `-nohidden` is the default. `-norecurse` walks only the siblings of ITEM. Gives an empty string for the last row, the root, and a detached item.}
        returns {An ID, or an empty string.}
        see {{ttk::treeview before} {ttk::treeview range}}
        example {
            ttk::treeview .ttvaf
            .ttvaf insert {} end -id a
            .ttvaf insert a end -id a1
            .ttvaf insert {} end -id b
            .ttvaf item a -open 1
            list [.ttvaf after a] [.ttvaf after a1] [.ttvaf after -norecurse a]
        } {a1 b b}
        error {ttk::treeview .ttvaf2; .ttvaf2 after -bogus {}} {bad option "-bogus": must be -hidden, -nohidden, -recurse, -recursive, or -norecurse} {TCL LOOKUP INDEX option -bogus}
        error {ttk::treeview .ttvaf3; .ttvaf3 after} {wrong # args: should be ".ttvaf3 after ?-hidden? ?-norecurse? item"} {TCL WRONGARGS}
        option -hidden {
            type {flag}
            summary {Walks the hidden items and the children of a closed item too.}
        }
        option -nohidden {
            type {flag}
            summary {Skips the hidden items, which is the default.}
        }
        option -norecurse {
            type {flag}
            summary {Walks only the siblings of ITEM.}
        }
    }
    subcommand before {
        tcl 9.1
        synopsis {PATHNAME before ?-hidden? ?-norecurse? ITEM}
        summary {Gives the item of the row above.}
        description {Gives the ID of the item before ITEM in the order of the rows: the last row under the previous sibling, or else the parent. `-hidden` also walks the hidden items and the children of a closed item. `-nohidden` is the default. `-norecurse` walks only the siblings of ITEM. Gives an empty string for the first row, the root, and a detached item.}
        returns {An ID, or an empty string.}
        see {{ttk::treeview after} {ttk::treeview range}}
        example {
            ttk::treeview .ttvbe
            .ttvbe insert {} end -id a
            .ttvbe insert a end -id a1
            .ttvbe insert {} end -id b
            .ttvbe item a -open 1
            list [.ttvbe before b] [.ttvbe before a1] [.ttvbe before -norecurse b]
        } {a1 a a}
        error {ttk::treeview .ttvbe2; .ttvbe2 before nosuch} {Item nosuch not found} NONE -tcl 8.6
        error {ttk::treeview .ttvbe2; .ttvbe2 before nosuch} {Item nosuch not found} {TTK TREE ITEM} -tcl 9.1
        option -hidden {
            type {flag}
            summary {Walks the hidden items and the children of a closed item too.}
        }
        option -nohidden {
            type {flag}
            summary {Skips the hidden items, which is the default.}
        }
        option -norecurse {
            type {flag}
            summary {Walks only the siblings of ITEM.}
        }
    }
    subcommand range {
        tcl 9.1
        synopsis {PATHNAME range ?-hidden? ?-norecurse? FIRST LAST}
        summary {Gives the items of the rows from one item to another.}
        description {Gives the IDs from FIRST to LAST in the order of `after`, or in the order of `before` when LAST is above FIRST. `-hidden` also walks the hidden items and the children of a closed item. `-nohidden` is the default. `-norecurse` walks only the siblings of FIRST. Gives an empty list for the root and for a detached FIRST.}
        returns {A list of IDs.}
        see {{ttk::treeview after} {ttk::treeview before}}
        example {
            ttk::treeview .ttvra
            .ttvra insert {} end -id a
            .ttvra insert a end -id a1
            .ttvra insert {} end -id b
            .ttvra item a -open 1
            list [.ttvra range a b] [.ttvra range b a]
        } {{a a1 b} {b a1 a}}
        error {ttk::treeview .ttvra2; .ttvra2 range {}} {wrong # args: should be ".ttvra2 range ?-hidden? ?-norecurse? first last"} {TCL WRONGARGS}
        option -hidden {
            type {flag}
            summary {Walks the hidden items and the children of a closed item too.}
        }
        option -nohidden {
            type {flag}
            summary {Skips the hidden items, which is the default.}
        }
        option -norecurse {
            type {flag}
            summary {Walks only the siblings of FIRST.}
        }
    }
    subcommand size {
        tcl 9.1
        synopsis {PATHNAME size ?-hidden? ?-recurse? ITEM}
        summary {Counts the children of an item.}
        description {Gives the count of the children of ITEM that are not hidden. `-hidden` also counts the hidden children. `-recurse` also counts the items under each open child, and with `-hidden` under each child.}
        returns {An integer.}
        see {{ttk::treeview children}}
        example {
            ttk::treeview .ttvsz
            .ttvsz insert {} end -id a
            .ttvsz insert a end -id a1
            .ttvsz insert {} end -id b
            .ttvsz item b -hidden 1
            list [.ttvsz size {}] [.ttvsz size -hidden {}] [.ttvsz size -hidden -recurse {}]
        } {1 2 3}
        error {ttk::treeview .ttvsz2; .ttvsz2 size nosuch} {Item nosuch not found} NONE -tcl 8.6
        error {ttk::treeview .ttvsz2; .ttvsz2 size nosuch} {Item nosuch not found} {TTK TREE ITEM} -tcl 9.1
        option -hidden {
            type {flag}
            summary {Counts the hidden children too.}
        }
        option -recurse {
            type {flag}
            summary {Counts the items under each open child too.}
        }
    }
    subcommand visible {
        tcl 9.1
        synopsis {PATHNAME visible ITEM}
        summary {Tells whether an item has a row.}
        description {Gives 1 when ITEM is attached, it and each ancestor are not hidden, and each ancestor is open. The root gives 1.}
        returns {1 or 0.}
        see {{ttk::treeview see}}
        example {
            ttk::treeview .ttvvi
            .ttvvi insert {} end -id a
            .ttvvi insert a end -id a1
            .ttvvi insert {} end -id b
            list [.ttvvi visible a] [.ttvvi visible a1]
        } {1 0}
        error {ttk::treeview .ttvvi2; .ttvvi2 visible} {wrong # args: should be ".ttvvi2 visible item"} {TCL WRONGARGS}
    }
    subcommand depth {
        tcl 9.1
        synopsis {PATHNAME depth ITEM}
        summary {Gives the level of an item.}
        description {Gives the count of levels between ITEM and the root. The root and a detached item give 0.}
        returns {An integer.}
        see {{ttk::treeview parent}}
        example {
            ttk::treeview .ttvdp
            .ttvdp insert {} end -id a
            .ttvdp insert a end -id a1
            .ttvdp insert {} end -id b
            list [.ttvdp depth {}] [.ttvdp depth a] [.ttvdp depth a1]
        } {0 1 2}
        error {ttk::treeview .ttvdp2; .ttvdp2 depth nosuch} {Item nosuch not found} NONE -tcl 8.6
        error {ttk::treeview .ttvdp2; .ttvdp2 depth nosuch} {Item nosuch not found} {TTK TREE ITEM} -tcl 9.1
    }
    subcommand haschildren {
        tcl 9.1
        synopsis {PATHNAME haschildren ITEM}
        summary {Tells whether an item has children.}
        description {Gives 1 when ITEM has at least one child.}
        returns {1 or 0.}
        see {{ttk::treeview children}}
        example {
            ttk::treeview .ttvhc
            .ttvhc insert {} end -id a
            .ttvhc insert a end -id a1
            .ttvhc insert {} end -id b
            list [.ttvhc haschildren a] [.ttvhc haschildren b]
        } {1 0}
        error {ttk::treeview .ttvhc2; .ttvhc2 haschildren nosuch} {Item nosuch not found} NONE -tcl 8.6
        error {ttk::treeview .ttvhc2; .ttvhc2 haschildren nosuch} {Item nosuch not found} {TTK TREE ITEM} -tcl 9.1
    }
    subcommand detached {
        tcl 9.1
        synopsis {PATHNAME detached ?-all|ITEM?}
        summary {Gives the detached items.}
        description {With no argument, gives each detached item without the items under it, in no order. With `-all`, gives each detached item and each item under it. With ITEM, gives 1 when ITEM or an ancestor is detached.}
        returns {A list of IDs, or 1 or 0.}
        see {{ttk::treeview detach}}
        example {
            ttk::treeview .ttvdd
            .ttvdd insert {} end -id a
            .ttvdd insert a end -id a1
            .ttvdd insert {} end -id b
            .ttvdd detach a
            list [.ttvdd detached] [lsort [.ttvdd detached -all]] [.ttvdd detached a1] [.ttvdd detached b]
        } {a {a a1} 1 0}
        error {ttk::treeview .ttvdd2; .ttvdd2 detached {} x} {wrong # args: should be ".ttvdd2 detached ?-all|item?"} {TCL WRONGARGS}
        option -all {
            type {flag}
            summary {Gives each detached item and each item under it.}
        }
    }
    subcommand identifier {
        tcl 9.1
        synopsis {PATHNAME identifier ITEM INDEX}
        summary {Gives the child of an item at an index.}
        description {Gives the ID of the child of ITEM at INDEX: `first`, `last`, `end`, `end-N`, `M+N`, `M-N`, or a number. Here `end` is the last child. An index out of the list gives the first or the last child.}
        returns {An ID, or an empty string for an item with no children.}
        see {{ttk::treeview index}}
        example {
            ttk::treeview .ttvid
            .ttvid insert {} end -id a
            .ttvid insert a end -id a1
            .ttvid insert {} end -id b
            list [.ttvid identifier {} last] [.ttvid identifier {} end-1] [.ttvid identifier {} 9]
        } {b a b}
        error {ttk::treeview .ttvid2; .ttvid2 identifier {} en} {bad index "en": must be first, last, end, end-n, m+n, m-n, or an index number >= 0} NONE
    }
    subcommand expand {
        tcl 9.1
        synopsis {PATHNAME expand ?-recurse? ITEMS}
        summary {Opens items.}
        description {Sets `-open` of each item of the list ITEMS that has children, as `item ITEM -open` does. With `-recurse`, it also opens each item with children under them. A leaf stays closed, as in Tk 9.1. An empty list is the root.}
        returns {An empty string.}
        see {{ttk::treeview item}}
        example {
            ttk::treeview .ttvex
            .ttvex insert {} end -id a
            .ttvex insert a end -id a1
            .ttvex insert {} end -id b
            .ttvex expand -recurse {}
            list [.ttvex item a -open] [.ttvex item a1 -open]
        } {1 0}
        error {ttk::treeview .ttvex2; .ttvex2 expand} {wrong # args: should be ".ttvex2 expand ?-recurse? items"} {TCL WRONGARGS}
        option -recurse {
            type {flag}
            summary {Also opens each item with children under ITEMS.}
        }
    }
    subcommand collapse {
        tcl 9.1
        synopsis {PATHNAME collapse ?-recurse? ITEMS}
        summary {Closes items.}
        description {Sets `-open` of each item of the list ITEMS, as `item ITEM -open` does. With `-recurse`, it also closes each item under them. An empty list is the root.}
        returns {An empty string.}
        see {{ttk::treeview item}}
        example {
            ttk::treeview .ttvco
            .ttvco insert {} end -id a
            .ttvco insert a end -id a1
            .ttvco insert {} end -id b
            .ttvco expand -recurse {}
            .ttvco collapse -recurse {}
            list [.ttvco item a -open] [.ttvco item a1 -open]
        } {0 0}
        error {ttk::treeview .ttvco2; .ttvco2 collapse} {wrong # args: should be ".ttvco2 collapse ?-recurse? items"} {TCL WRONGARGS}
        option -recurse {
            type {flag}
            summary {Also closes each item under ITEMS.}
        }
    }
    subcommand hide {
        tcl 9.1
        synopsis {PATHNAME hide ?-recurse? ITEMS}
        summary {Hides items.}
        description {Sets `-hidden` of each item of the list ITEMS to 1. A hidden item and the items under it have no row. With `-recurse`, it also sets each item under them. An empty list is the root.}
        returns {An empty string.}
        see {{ttk::treeview item}}
        example {
            ttk::treeview .ttvhid
            .ttvhid insert {} end -id a
            .ttvhid insert a end -id a1
            .ttvhid insert {} end -id b
            .ttvhid hide -recurse {}
            list [.ttvhid item a -hidden] [.ttvhid item a1 -hidden]
        } {1 1}
        error {ttk::treeview .ttvhid2; .ttvhid2 hide nosuch} {Item nosuch not found} NONE -tcl 8.6
        error {ttk::treeview .ttvhid2; .ttvhid2 hide nosuch} {Item nosuch not found} {TTK TREE ITEM} -tcl 9.1
        option -recurse {
            type {flag}
            summary {Also hides each item under ITEMS.}
        }
    }
    subcommand unhide {
        tcl 9.1
        synopsis {PATHNAME unhide ?-recurse? ITEMS}
        summary {Shows hidden items.}
        description {Sets `-hidden` of each item of the list ITEMS to 0. A hidden item and the items under it have no row. With `-recurse`, it also sets each item under them. An empty list is the root.}
        returns {An empty string.}
        see {{ttk::treeview item}}
        example {
            ttk::treeview .ttvunh
            .ttvunh insert {} end -id a
            .ttvunh insert a end -id a1
            .ttvunh insert {} end -id b
            .ttvunh hide -recurse {}
            .ttvunh unhide -recurse {}
            list [.ttvunh item a -hidden] [.ttvunh item a1 -hidden]
        } {0 0}
        error {ttk::treeview .ttvunh2; .ttvunh2 unhide nosuch} {Item nosuch not found} NONE -tcl 8.6
        error {ttk::treeview .ttvunh2; .ttvunh2 unhide nosuch} {Item nosuch not found} {TTK TREE ITEM} -tcl 9.1
        option -recurse {
            type {flag}
            summary {Also shows each item under ITEMS.}
        }
    }
    subcommand current {
        tcl 9.1
        synopsis {PATHNAME current}
        summary {Gives the item and the column under the pointer.}
        description {Gives a list of the ID of the item under the pointer and the ID of its column, `#0` for the tree column, or an empty string when the pointer is on no item. Bindings of `<Motion>`, `<Enter>`, and `<Leave>` use it.}
        returns {A list of an ID and a column ID, or an empty string.}
        see {{ttk::treeview identify}}
        example {
            ttk::treeview .ttvcu
            .ttvcu current
        } {}
        error {ttk::treeview .ttvcu2; .ttvcu2 current x} {wrong # args: should be ".ttvcu2 current"} {TCL WRONGARGS}
    }
    subcommand xview {
        synopsis {PATHNAME xview}
        synopsis {PATHNAME xview moveto FRACTION}
        synopsis {PATHNAME xview scroll COUNT units|pages|pixels}
        summary {Gives or moves the horizontal view of the columns.}
        description {With no argument, gives two fractions: the start and the end of the visible part of the width of the columns. `moveto` and `scroll` move the view, as for the other widgets that scroll.}
        returns {Two fractions, or an empty string.}
        see {{ttk::treeview yview}}
        example {
            ttk::treeview .ttvxv
            pack .ttvxv
            update
            .ttvxv xview
        } {0.0 1.0}
        error {ttk::treeview .ttvxv2; .ttvxv2 xview scroll x units} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {ttk::treeview .ttvxv2; .ttvxv2 xview scroll x units} {expected floating-point number but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    subcommand yview {
        synopsis {PATHNAME yview}
        synopsis {PATHNAME yview moveto FRACTION}
        synopsis {PATHNAME yview scroll COUNT units|pages|pixels}
        summary {Gives or moves the vertical view of the rows.}
        description {With no argument, gives two fractions: the start and the end of the visible part of the rows. `moveto` puts that fraction of the rows at the top. `scroll` moves by COUNT rows or COUNT pages.}
        returns {Two fractions, or an empty string.}
        see {{ttk::treeview see} {ttk::treeview xview}}
        example {
            ttk::treeview .ttvyv -height 5
            for {set i 0} {$i < 20} {incr i} {.ttvyv insert {} end}
            pack .ttvyv
            update
            .ttvyv yview scroll 2 units
            update
            expr {[lindex [.ttvyv yview] 0] > 0}
        } 1
        error {ttk::treeview .ttvyv2; .ttvyv2 yview foo} {expected integer but got "foo"} {TCL VALUE INTEGER} -tcl 8.6
        error {ttk::treeview .ttvyv2; .ttvyv2 yview foo} {expected integer but got "foo"} {TCL VALUE NUMBER} -tcl 9.1
    }
    subcommand state {
        synopsis {PATHNAME state ?STATESPEC?}
        summary {Gives the state flags of the widget, or turns flags on and off.}
        description {
            With no argument, gives the list of the flags that are on. The flags are `active`, `disabled`, `focus`, `pressed`, `selected`, `background`, `alternate`, `invalid`, `readonly`, `hover`, and the user flags `user1` to `user6`.

            STATESPEC is a list of flags. A flag turns on, and a flag with a `!` before it turns off. The result is a spec that undoes the change: the flags that changed, each with the opposite form. A script can give that result to `state` to restore the old flags.
        }
        returns {The flags that are on, or a spec that undoes the change.}
        see {{ttk::treeview instate}}
        example {
            ttk::treeview .ttvsx
            .ttvsx state {disabled}
        } !disabled
        example {
            ttk::treeview .ttvsx2
            .ttvsx2 state {disabled invalid}
            .ttvsx2 instate {disabled invalid}
        } 1
        example {
            ttk::treeview .ttvsx3
            set undo [.ttvsx3 state readonly]
            .ttvsx3 state $undo
            .ttvsx3 instate readonly
        } 0
        error {ttk::treeview .ttvsx4; .ttvsx4 state bogus} {Invalid state name bogus} {TTK VALUE STATE}
        error {ttk::treeview .ttvsx5; .ttvsx5 state a b} {wrong # args: should be ".ttvsx5 state state-spec"} {TCL WRONGARGS}
    }
    subcommand instate {
        synopsis {PATHNAME instate STATESPEC ?SCRIPT?}
        summary {Tests the state flags of the widget, and runs a script when they match.}
        description {
            STATESPEC is a list of flags, each with an optional `!` before it. The spec matches when each plain flag is on and each flag with `!` is off. With no SCRIPT, gives 1 for a match and 0 for no match. With SCRIPT, runs it at the global level on a match and gives its result, else gives an empty string.
        }
        returns {1 or 0, or the result of SCRIPT.}
        see {{ttk::treeview state}}
        example {
            ttk::treeview .ttvis
            .ttvis state disabled
            list [.ttvis instate disabled] [.ttvis instate !disabled]
        } {1 0}
        example {
            ttk::treeview .ttvis2
            .ttvis2 instate !disabled {list ok}
        } ok
        error {ttk::treeview .ttvis3; .ttvis3 instate} {wrong # args: should be ".ttvis3 instate state-spec ?script?"} {TCL WRONGARGS}
        error {ttk::treeview .ttvis4; .ttvis4 instate bogus} {Invalid state name bogus} {TTK VALUE STATE}
    }
    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the widget.}
        description {
            Gives the value of OPTION. With no value from the script, the value is the default of the option. The option needs its full name.
        }
        returns {The value of the option.}
        see {{ttk::treeview configure}}
        example {
            ttk::treeview .ttvcg -cursor hand2
            .ttvcg cget -cursor
        } hand2
        error {ttk::treeview .ttvcg3; .ttvcg3 cget -bogus} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
        error {ttk::treeview .ttvcg4; .ttvcg4 cget} {wrong # args: should be ".ttvcg4 cget option"} {TCL WRONGARGS}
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
        see {{ttk::treeview cget}}
        example {
            ttk::treeview .ttvcf -cursor hand2
            .ttvcf configure -cursor
        } {-cursor cursor Cursor {} hand2}
        example {
            ttk::treeview .ttvcf3
            llength [.ttvcf3 configure]
        } 12 -tcl 8.6
        example {
            ttk::treeview .ttvcf3
            llength [.ttvcf3 configure]
        } 18 -tcl 9.1
        error {ttk::treeview .ttvcf4; .ttvcf4 configure -cursor hand2 -style} {value for "-style" missing} {TK VALUE_MISSING}
        error {ttk::treeview .ttvcf5; .ttvcf5 configure -bogus 1} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
    }
}
