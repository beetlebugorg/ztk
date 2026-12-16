# The reference of the geometry manager grid. The format is the format
# of ztcl (docs/dev/reference-format.md in the ztcl repository).

command grid {
    area geometry
    kind command
    since 1.0.0-beta.1
    synopsis {grid WINDOW ?WINDOW ...? ?OPTION VALUE ...?}
    synopsis {grid SUBCOMMAND ?ARG ...?}
    summary {Puts widgets in the cells of a table of rows and columns in a container.}
    description {
        The geometry manager `grid` puts each widget in a cell of a table in its container, or in a block of cells with `-columnspan` and `-rowspan`. A column is as wide as its widest widget, and a row is as tall as its tallest widget. `grid columnconfigure` and `grid rowconfigure` give a column or a row a minimum size, a padding, a weight for extra space, and a group of equal sizes.

        A first word that starts with a dot is the same as `grid configure`. The words of one call are one row: each WINDOW goes in the next column. Three words in place of a WINDOW change the layout of the row.

        - **`-`**: The widget at the left gets one more column in its `-columnspan`.
        - **`x`**: The column stays empty.
        - **`^`**: The widget above in the same column gets one more row in its `-rowspan`.

        By default the container changes its requested size to the size of the table. `grid propagate` turns this off. A toplevel cannot be in a grid. A widget has one geometry manager at a time. A container with widgets of `pack` cannot also have widgets of `grid`.
    }
    see {{grid configure} {grid columnconfigure} {grid info} pack place winfo label button}
    difference {Some errors of `grid` still have the `-errorcode` `NONE`. Tk 8.6.16 gives a code such as `TK VALUE STICKY` or `TK GEOMETRY TOPLEVEL`.}
    example {
        frame .tb
        foreach n {a b c d} { frame .tb.$n -width 20 -height 10 }
        grid .tb.a .tb.b
        grid .tb.c .tb.d
        pack .tb
        update
        list [grid size .tb] [winfo x .tb.b] [winfo y .tb.c]
    } {{2 2} 20 10} -note {Each call is one row, and each widget of a call is in the next column.}
    example {
        frame .rel
        frame .rel.a
        frame .rel.b
        frame .rel.c
        grid .rel.a - -
        grid .rel.b x .rel.c
        list [dict get [grid info .rel.a] -columnspan] [dict get [grid info .rel.c] -column]
    } {3 2} -note {`-` extends the first widget over three columns, and `x` leaves the middle column of the second row empty.}
    example {
        frame .up
        frame .up.a
        frame .up.b
        frame .up.c
        grid .up.a .up.b
        grid .up.c ^
        dict get [grid info .up.b] -rowspan
    } 2
    error {grid} {wrong # args: should be "grid option arg ?arg ...?"} {TCL WRONGARGS}
    error {grid bogus .x} {bad option "bogus": must be anchor, bbox, columnconfigure, configure, content, forget, info, location, propagate, remove, rowconfigure, size, or slaves} {TCL LOOKUP INDEX option bogus} -tcl 8.6
    error {grid bogus .x} {bad option "bogus": must be anchor, bbox, columnconfigure, configure, content, forget, info, location, propagate, remove, rowconfigure, or size} {TCL LOOKUP INDEX option bogus} -tcl 9.1
    error {grid c .x} {ambiguous option "c": must be anchor, bbox, columnconfigure, configure, content, forget, info, location, propagate, remove, rowconfigure, size, or slaves} {TCL LOOKUP INDEX option c} -tcl 8.6
    error {grid c .x} {ambiguous option "c": must be anchor, bbox, columnconfigure, configure, content, forget, info, location, propagate, remove, rowconfigure, or size} {TCL LOOKUP INDEX option c} -tcl 9.1
    error {grid .} {can't manage ".": it's a top-level window} {TK GEOMETRY TOPLEVEL}

    option -column {
        value N
        type integer
        default {the next column}
        summary {The column of the widget, from 0.}
        description {
            With no `-column`, the first WINDOW of a call goes in column 0 and each other WINDOW in the column after the last one.
        }
        example {
            frame .co
            frame .co.a
            grid .co.a -column 3
            dict get [grid info .co.a] -column
        } 3
        error {
            frame .co2
            grid .co2 -column -1
        } {bad column value "-1": must be a non-negative integer} NONE
    }
    option -columnspan {
        value N
        type integer
        default 1
        summary {The count of columns that the widget fills, from its `-column` to the right.}
        description {
            The widget gets the width of N columns and their padding. A `-` after the widget in the call adds one column.
        }
        example {
            frame .cs
            frame .cs.a
            grid .cs.a -columnspan 2
            grid size .cs
        } {2 1}
        error {
            frame .cs2
            grid .cs2 -columnspan 0
        } {bad columnspan value "0": must be a positive integer} NONE
    }
    option -in {
        value CONTAINER
        type {window name}
        default {the parent}
        summary {The container of the widgets, in place of their parent.}
        description {
            CONTAINER must be the parent of the widget or a descendant of that parent, and it cannot be the widget itself.
        }
        example {
            frame .gi1
            frame .gi2
            grid .gi2 -in .gi1
            grid slaves .gi1
        } .gi2
        error {
            frame .gi3
            grid .gi3 -in .gi3
        } {window can't be managed in itself} NONE
        error {
            frame .gi4
            frame .gi5
            button .gi5.b
            grid .gi5.b -in .gi4
        } {can't put .gi5.b inside .gi4} NONE -tcl 8.6
        error {
            frame .gi4n
            frame .gi5n
            button .gi5n.bn
            grid .gi5n.bn -in .gi4n
        } {can't put ".gi5n.bn" inside ".gi4n"} NONE -tcl 9.1
    }
    option -ipadx {
        value DISTANCE
        type {screen distance}
        default 0
        summary {Space added inside the widget at the left and the right.}
        description {
            The widget gets a width of its requested width plus two times DISTANCE. The value must not be negative.
        }
        example {
            frame .ix
            frame .ix.a -width 10 -height 10
            grid .ix.a -ipadx 5
            pack .ix
            update
            winfo width .ix.a
        } 20
        error {
            frame .ix2
            grid .ix2 -ipadx -1
        } {bad ipadx value "-1": must be positive screen distance} {TK VALUE PADDING DIST}
    }
    option -ipady {
        value DISTANCE
        type {screen distance}
        default 0
        summary {Space added inside the widget above and below.}
        description {
            The widget gets a height of its requested height plus two times DISTANCE. The value must not be negative.
        }
        example {
            frame .iy
            frame .iy.a -width 10 -height 10
            grid .iy.a -ipady 3
            pack .iy
            update
            winfo height .iy.a
        } 16
        error {
            frame .iy2
            grid .iy2 -ipady x
        } {bad ipady value "x": must be positive screen distance} {TK VALUE PADDING DIST}
    }
    option -padx {
        value PAD
        type {one or two screen distances}
        default 0
        summary {Free space outside the widget at the left and the right of its cell.}
        description {
            One distance puts the same space at the two sides. A list of two distances puts the first at the left and the second at the right. The space is part of the cell and stays empty. The values must not be negative.
        }
        example {
            frame .px
            frame .px.a -width 10 -height 10
            grid .px.a -padx {3 4}
            pack .px
            update
            list [winfo reqwidth .px] [winfo x .px.a] [dict get [grid info .px.a] -padx]
        } {17 3 {3 4}}
        error {
            frame .px2
            grid .px2 -padx {1 2 3}
        } {wrong number of parts to pad specification} NONE
    }
    option -pady {
        value PAD
        type {one or two screen distances}
        default 0
        summary {Free space outside the widget above and below it in its cell.}
        description {
            One distance puts the same space above and below. A list of two distances puts the first above and the second below. The values must not be negative.
        }
        example {
            frame .py
            frame .py.a -width 10 -height 10
            grid .py.a -pady 5
            pack .py
            update
            list [winfo reqheight .py] [winfo y .py.a]
        } {20 5}
        error {
            frame .py2
            grid .py2 -pady -2
        } {bad pad value "-2": must be positive screen distance} {TK VALUE PADDING DIST}
    }
    option -row {
        value N
        type integer
        default {the next row}
        summary {The row of the widget, from 0.}
        description {
            With no `-row`, a call puts its widgets in the row after the last row of the table.
        }
        example {
            frame .ro
            frame .ro.a
            frame .ro.b
            grid .ro.a -row 2
            grid .ro.b
            list [dict get [grid info .ro.a] -row] [dict get [grid info .ro.b] -row]
        } {2 3}
        error {
            frame .ro2
            grid .ro2 -row x
        } {bad row value "x": must be a non-negative integer} NONE
    }
    option -rowspan {
        value N
        type integer
        default 1
        summary {The count of rows that the widget fills, from its `-row` down.}
        description {
            The widget gets the height of N rows and their padding. A `^` in the next call, in the same column, adds one row.
        }
        example {
            frame .rs
            frame .rs.a
            grid .rs.a -rowspan 3
            grid size .rs
        } {1 3}
        error {
            frame .rs2
            grid .rs2 -rowspan 0
        } {bad rowspan value "0": must be a positive integer} NONE
    }
    option -sticky {
        value SIDES
        type {sides}
        default {}
        summary {The sides of its cell that the widget sticks to.}
        description {
            SIDES has any of the letters `n`, `s`, `e`, and `w`, in any order, with spaces or commas between them. A widget that sticks to two opposite sides stretches to fill the cell in that direction. A widget that sticks to one side of a pair moves to that side. With no letter of a pair, the widget is at the center of the cell in that direction. `grid info` gives the letters in the order `n`, `e`, `s`, `w`.
        }
        example {
            frame .st -width 100 -height 40
            grid propagate .st 0
            pack .st
            frame .st.a -width 10 -height 10
            grid .st.a -sticky ew
            grid columnconfigure .st 0 -weight 1
            update
            list [winfo x .st.a] [winfo width .st.a]
        } {0 100}
        example {
            frame .st2
            frame .st2.a
            grid .st2.a -sticky {s, n}
            dict get [grid info .st2.a] -sticky
        } ns
        error {
            frame .st3
            grid .st3 -sticky q
        } {bad stickyness value "q": must be a string containing n, e, s, and/or w} {TK VALUE STICKY}
    }

    subcommand configure {
        synopsis {grid configure WINDOW ?WINDOW ...? ?OPTION VALUE ...?}
        summary {Puts the widgets in the grid with the options, or changes the options of widgets in the grid.}
        description {
            The words of the call are one row of the table, as for `grid WINDOW`. A widget that is already in the grid keeps each option that the call does not give. An option name can be a unique short form, such as `-col`.
        }
        returns {An empty string.}
        see {grid {grid info}}
        example {
            frame .cf
            frame .cf.a
            grid configure .cf.a -row 1 -column 1
            grid configure .cf.a -padx 7
            lrange [grid info .cf.a] 2 5
        } {-column 1 -row 1}
        error {grid configure} {wrong # args: should be "grid option arg ?arg ...?"} {TCL WRONGARGS}
        error {
            frame .cf2
            grid .cf2 -row
        } {extra option or option with no value} NONE
        error {
            frame .cf3
            grid .cf3 -bogus 1
        } {bad option "-bogus": must be -column, -columnspan, -in, -ipadx, -ipady, -padx, -pady, -row, -rowspan, or -sticky} {TCL LOOKUP INDEX option -bogus}
    }

    subcommand forget {
        synopsis {grid forget WINDOW ?WINDOW ...?}
        summary {Takes widgets out of the grid and off the screen, and drops their options.}
        description {
            Each WINDOW leaves the grid and is not shown. The widget still exists. Its grid options go back to their defaults, so a new `grid` call puts it in the next free cell. A WINDOW that is not in a grid is left as it is. When the last WINDOW leaves a container, the container keeps its requested size, as in Tk, and with Tcl 9 it gets the virtual event `<<NoManagedChild>>`.
        }
        returns {An empty string.}
        see {{grid remove} grid}
        example {
            frame .fg
            frame .fg.a
            grid .fg.a -row 1 -column 1
            grid forget .fg.a
            grid .fg.a
            lrange [grid info .fg.a] 2 5
        } {-column 0 -row 0}
        error {grid forget .fg.none} {bad window path name ".fg.none"} {TK LOOKUP WINDOW .fg.none}
    }

    subcommand remove {
        synopsis {grid remove WINDOW ?WINDOW ...?}
        summary {Takes widgets out of the grid and off the screen, and keeps their options.}
        description {
            Each WINDOW leaves the grid and is not shown, as with `grid forget`. The widget keeps its grid options, so a new `grid` call with no options puts it back in the same cell, in the same container of `-in` while that container exists.
        }
        returns {An empty string.}
        see {{grid forget} grid}
        example {
            frame .rm
            frame .rm.a
            grid .rm.a -row 1 -column 1 -padx 7
            grid remove .rm.a
            set out [grid slaves .rm]
            grid .rm.a
            list $out [lrange [grid info .rm.a] 2 5]
        } {{} {-column 1 -row 1}}
        error {grid remove .rm.none} {bad window path name ".rm.none"} {TK LOOKUP WINDOW .rm.none}
    }

    subcommand info {
        synopsis {grid info WINDOW}
        summary {Gives the grid options of a widget.}
        description {
            Gives a list of option and value pairs: `-in`, `-column`, `-row`, `-columnspan`, `-rowspan`, `-ipadx`, `-ipady`, `-padx`, `-pady`, and `-sticky`, in that order. A widget that is not in a grid gives an empty list.
        }
        returns {A list of options and values, or an empty list.}
        see {{grid configure}}
        example {
            frame .if
            frame .if.a
            grid .if.a -row 2 -column 3 -sticky nsew
            grid info .if.a
        } {-in .if -column 3 -row 2 -columnspan 1 -rowspan 1 -ipadx 0 -ipady 0 -padx 0 -pady 0 -sticky nesw}
        example {
            frame .if2
            grid info .if2
        } {}
        error {grid info .if3 x} {wrong # args: should be "grid info window"} {TCL WRONGARGS}
    }

    subcommand slaves {
        synopsis {grid slaves CONTAINER ?-row N? ?-column N?}
        summary {Gives the widgets in the grid of a container, the last one first.}
        description {
            Gives the names of the widgets in the grid of CONTAINER, in the reverse order of their entry into the grid. `-row` and `-column` keep only the widgets whose cells include that row or that column. `grid content` is the same command.
        }
        returns {A list of widget names.}
        see {{grid content} {grid size}}
        example {
            frame .sl
            foreach n {a b c d} { frame .sl.$n }
            grid .sl.a .sl.b
            grid .sl.c .sl.d
            list [grid slaves .sl] [grid slaves .sl -row 0] [grid slaves .sl -column 1]
        } {{.sl.d .sl.c .sl.b .sl.a} {.sl.b .sl.a} {.sl.d .sl.b}}
        error {grid slaves .sl -foo 1} {bad option "-foo": must be -column or -row} {TCL LOOKUP INDEX option -foo}
        error {grid slaves .sl -row x} {expected integer but got "x"} {TCL VALUE NUMBER}
        option -row {
            type {integer}
            summary {Keeps only the widgets whose cells include that row.}
        }
        option -column {
            type {integer}
            summary {Keeps only the widgets whose cells include that column.}
        }
    }

    subcommand content {
        synopsis {grid content CONTAINER ?-row N? ?-column N?}
        summary {Gives the widgets in the grid of a container, the last one first.}
        description {
            The same command as `grid slaves`, with the name of Tk 8.7 and later.
        }
        returns {A list of widget names.}
        see {{grid slaves}}
        example {
            frame .ct
            frame .ct.a
            grid .ct.a
            grid content .ct
        } .ct.a
        error {grid content .ct -bad 1} {bad option "-bad": must be -column or -row} {TCL LOOKUP INDEX option -bad}
        option -row {
            type {integer}
            summary {Keeps only the widgets whose cells include that row.}
        }
        option -column {
            type {integer}
            summary {Keeps only the widgets whose cells include that column.}
        }
    }

    subcommand size {
        synopsis {grid size CONTAINER}
        summary {Gives the count of columns and of rows of the grid of a container.}
        description {
            The count includes each column and each row up to the last one that a widget fills, and each one that `grid columnconfigure` or `grid rowconfigure` gave a non-default value.
        }
        returns {A list of two integers: the columns and the rows.}
        see {{grid slaves}}
        example {
            frame .sz
            frame .sz.a
            grid .sz.a -row 2 -column 3 -columnspan 2
            grid size .sz
        } {5 3}
        example {
            frame .sz2
            grid size .sz2
        } {0 0}
        error {grid size .sz.none} {bad window path name ".sz.none"} {TK LOOKUP WINDOW .sz.none}
        error {grid size .sz x} {wrong # args: should be "grid size window"} {TCL WRONGARGS}
    }

    subcommand bbox {
        synopsis {grid bbox CONTAINER ?COLUMN ROW? ?COLUMN2 ROW2?}
        summary {Gives the box of the grid, of a cell, or of a block of cells, in pixels.}
        description {
            With no cell, gives the box of the whole grid. With one cell, gives the box of that cell. With two cells, gives the box of the block from the one cell to the other. The values are the x and the y of the top left corner in the container, the width, and the height.
        }
        returns {A list of four integers: x, y, width, and height.}
        see {{grid location} {grid size}}
        example {
            frame .bb
            foreach n {a b c d} { frame .bb.$n -width 20 -height 10 }
            grid .bb.a .bb.b
            grid .bb.c .bb.d
            pack .bb
            update
            list [grid bbox .bb] [grid bbox .bb 1 0] [grid bbox .bb 0 0 1 1]
        } {{0 0 40 20} {20 0 20 10} {0 0 40 20}}
        error {grid bbox .bb 0} {wrong # args: should be "grid bbox master ?column row ?column row??"} {TCL WRONGARGS} -tcl 8.6
        error {grid bbox .bb 0} {wrong # args: should be "grid bbox window ?column row ?column row??"} {TCL WRONGARGS} -tcl 9.1
        error {grid bbox .bb.none} {bad window path name ".bb.none"} {TK LOOKUP WINDOW .bb.none}
    }

    subcommand location {
        synopsis {grid location CONTAINER X Y}
        summary {Gives the column and the row of the cell at a point of a container.}
        description {
            X and Y are distances from the top left corner of CONTAINER. A point left of the grid gives the column -1, and a point above the grid gives the row -1. As in Tk, the pixel at the right or the bottom edge of a cell is still in that cell, and widgets gridded since the last update count.
        }
        returns {A list of two integers: the column and the row.}
        see {{grid bbox}}
        example {
            frame .lo
            foreach n {a b c d} { frame .lo.$n -width 20 -height 10 }
            grid .lo.a .lo.b
            grid .lo.c .lo.d
            pack .lo
            update
            list [grid location .lo 25 15] [grid location .lo -5 -5]
        } {{1 1} {-1 -1}}
        error {grid location .lo x 1} {bad screen distance "x"} NONE -tcl 8.6
        error {grid location .lo x 1} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
        error {grid location .lo 1} {wrong # args: should be "grid location master x y"} {TCL WRONGARGS} -tcl 8.6
        error {grid location .lo 1} {wrong # args: should be "grid location window x y"} {TCL WRONGARGS} -tcl 9.1
    }

    subcommand anchor {
        synopsis {grid anchor CONTAINER ?ANCHOR?}
        summary {Gives or sets the place of the grid in a container larger than the grid.}
        description {
            When the container is larger than the grid, ANCHOR puts the grid at that side or corner of the container. The anchor has no effect in a direction where a column or a row has a weight. The default is `nw`. With no ANCHOR, gives the current value.
        }
        returns {The anchor, or an empty string when ANCHOR is given.}
        see {{grid propagate}}
        example {
            frame .an -width 100 -height 40
            grid propagate .an 0
            pack .an
            frame .an.a -width 10 -height 10
            grid .an.a
            set a [grid anchor .an]
            grid anchor .an se
            update
            list $a [winfo x .an.a] [winfo y .an.a]
        } {nw 90 30}
        error {grid anchor .an middle} {bad anchor "middle": must be n, ne, e, se, s, sw, w, nw, or center} {TCL LOOKUP INDEX anchor middle}
        error {grid anchor .an se x} {wrong # args: should be "grid anchor window ?anchor?"} {TCL WRONGARGS}
    }

    subcommand propagate {
        synopsis {grid propagate CONTAINER ?BOOLEAN?}
        summary {Gives or sets whether a container gets the size of its grid.}
        description {
            With BOOLEAN 1, the default, the container sets its requested size to the size of its grid. With 0, the container keeps the requested size of its own options, such as `-width` and `-height` of a frame. With no BOOLEAN, gives the current value.
        }
        returns {The current value, 0 or 1, or an empty string when BOOLEAN is given.}
        see {{grid anchor}}
        example {
            frame .pr -width 50 -height 30
            grid propagate .pr 0
            frame .pr.big -width 80 -height 80
            grid .pr.big
            update
            list [grid propagate .pr] [winfo reqwidth .pr] [winfo reqheight .pr]
        } {0 50 30}
        error {grid propagate .pr x} {expected boolean value but got "x"} {TCL VALUE NUMBER}
        error {grid propagate .pr 0 1} {wrong # args: should be "grid propagate window ?boolean?"} {TCL WRONGARGS}
    }

    subcommand columnconfigure {
        synopsis {grid columnconfigure CONTAINER INDEX}
        synopsis {grid columnconfigure CONTAINER INDEX OPTION}
        synopsis {grid columnconfigure CONTAINER INDEX OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of one or more columns of a grid.}
        description {
            INDEX is a column number, a list of column numbers, `all` for each column that has a widget, or the name of a widget in the grid for each of its columns. With no option, gives each option and its value for one column. With one option, gives its value. With pairs of options and values, sets them on each column of INDEX.
        }
        returns {A list of options and values, one value, or an empty string.}
        see {{grid rowconfigure} {grid size}}
        example {
            frame .cc
            grid columnconfigure .cc 0
        } {-minsize 0 -pad 0 -uniform {} -weight 0}
        example {
            frame .cc2
            frame .cc2.a
            grid .cc2.a
            grid columnconfigure .cc2 {0 1} -weight 2
            grid columnconfigure .cc2 .cc2.a -pad 3
            list [grid columnconfigure .cc2 1 -weight] [grid columnconfigure .cc2 0 -pad]
        } {2 3}
        error {grid columnconfigure .cc x -weight 1} {illegal index "x"} NONE
        error {grid columnconfigure .cc -1 -weight 1} {"-1" is out of range} NONE
        error {grid columnconfigure .cc {0 1}} {must specify a single element on retrieval} NONE
        error {grid columnconfigure .cc 0 -bogus 1} {bad option "-bogus": must be -minsize, -pad, -uniform, or -weight} NONE
        error {grid columnconfigure .cc} {wrong # args: should be "grid columnconfigure master index ?-option value ...?"} {TCL WRONGARGS} -tcl 8.6
        error {grid columnconfigure .cc} {wrong # args: should be "grid columnconfigure window index ?-option value ...?"} {TCL WRONGARGS} -tcl 9.1
        option -minsize {
            value DISTANCE
            type {screen distance}
            default 0
            summary {The smallest width of the column.}
            description {
                The column is at least DISTANCE wide, also with no widget in it.
            }
            example {
                frame .mn
                frame .mn.a -width 10 -height 10
                grid .mn.a
                grid columnconfigure .mn 0 -minsize 50
                pack .mn
                update
                winfo reqwidth .mn
            } 50
            error {grid columnconfigure .mn 0 -minsize x} {bad screen distance "x"} NONE -tcl 8.6
            error {grid columnconfigure .mn 0 -minsize x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
        }
        option -pad {
            value DISTANCE
            type {screen distance}
            default 0
            summary {Extra width of the column, half at each side of its widgets.}
            description {
                The column is DISTANCE wider than its widest widget. The value must not be negative.
            }
            example {
                frame .pd
                frame .pd.a -width 10 -height 10
                grid .pd.a
                grid columnconfigure .pd 0 -pad 6
                pack .pd
                update
                list [winfo reqwidth .pd] [winfo x .pd.a]
            } {16 3}
            error {grid columnconfigure .pd 0 -pad -1} {invalid arg "-pad": should be non-negative} NONE
        }
        option -uniform {
            value GROUP
            type string
            default {}
            summary {A group name: the columns of one group have the same width.}
            description {
                Each column with the same GROUP gets the width of the widest column of the group, in proportion to its `-weight`. An empty value puts the column in no group.
            }
            noerrors {Each string is a valid group name.}
            example {
                frame .un
                frame .un.a -width 10 -height 10
                frame .un.b -width 30 -height 10
                grid .un.a .un.b
                grid columnconfigure .un {0 1} -uniform g
                pack .un
                update
                winfo reqwidth .un
            } 60
        }
        option -weight {
            value N
            type integer
            default 0
            summary {The share of the extra width of the container that the column gets.}
            description {
                When the container is wider than the grid, the extra width goes to the columns in proportion to their weights. A column with the weight 0 keeps its width. The value must not be negative.
            }
            example {
                frame .wt -width 100 -height 40
                grid propagate .wt 0
                pack .wt
                frame .wt.a -width 10 -height 10
                grid .wt.a
                grid columnconfigure .wt 0 -weight 1
                update
                winfo x .wt.a
            } 45 -note {The column is 100 pixels wide, and the widget is at its center.}
            error {grid columnconfigure .wt 0 -weight -1} {invalid arg "-weight": should be non-negative} NONE
        }
    }

    subcommand rowconfigure {
        synopsis {grid rowconfigure CONTAINER INDEX}
        synopsis {grid rowconfigure CONTAINER INDEX OPTION}
        synopsis {grid rowconfigure CONTAINER INDEX OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of one or more rows of a grid.}
        description {
            The same command as `grid columnconfigure`, for rows. INDEX is a row number, a list of row numbers, `all`, or the name of a widget in the grid for each of its rows.
        }
        returns {A list of options and values, one value, or an empty string.}
        see {{grid columnconfigure}}
        example {
            frame .rc
            grid rowconfigure .rc 0 -weight 2 -minsize 30 -pad 4 -uniform u
            grid rowconfigure .rc 0
        } {-minsize 30 -pad 4 -uniform u -weight 2}
        error {grid rowconfigure .rc x -weight 1} {illegal index "x"} NONE
        error {grid rowconfigure .rc 0 -weight 1 -pad} {wrong # args: should be "grid rowconfigure master index ?-option value ...?"} {TCL WRONGARGS} -tcl 8.6
        error {grid rowconfigure .rc 0 -weight 1 -pad} {wrong # args: should be "grid rowconfigure window index ?-option value ...?"} {TCL WRONGARGS} -tcl 9.1
        option -minsize {
            value DISTANCE
            type {screen distance}
            default 0
            summary {The smallest height of the row.}
            description {
                The row is at least DISTANCE tall, also with no widget in it.
            }
            example {
                frame .rmn
                frame .rmn.a -width 10 -height 10
                grid .rmn.a
                grid rowconfigure .rmn 0 -minsize 40
                pack .rmn
                update
                winfo reqheight .rmn
            } 40
            error {grid rowconfigure .rmn 0 -minsize x} {bad screen distance "x"} NONE -tcl 8.6
            error {grid rowconfigure .rmn 0 -minsize x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
        }
        option -pad {
            value DISTANCE
            type {screen distance}
            default 0
            summary {Extra height of the row, half above and half below its widgets.}
            description {
                The row is DISTANCE taller than its tallest widget. The value must not be negative.
            }
            example {
                frame .rpd
                frame .rpd.a -width 10 -height 10
                grid .rpd.a
                grid rowconfigure .rpd 0 -pad 6
                pack .rpd
                update
                winfo reqheight .rpd
            } 16
            error {grid rowconfigure .rpd 0 -pad -1} {invalid arg "-pad": should be non-negative} NONE
        }
        option -uniform {
            value GROUP
            type string
            default {}
            summary {A group name: the rows of one group have the same height.}
            description {
                Each row with the same GROUP gets the height of the tallest row of the group, in proportion to its `-weight`.
            }
            noerrors {Each string is a valid group name.}
            example {
                frame .run
                frame .run.a -width 10 -height 10
                frame .run.b -width 10 -height 30
                grid .run.a
                grid .run.b
                grid rowconfigure .run {0 1} -uniform g
                pack .run
                update
                winfo reqheight .run
            } 60
        }
        option -weight {
            value N
            type integer
            default 0
            summary {The share of the extra height of the container that the row gets.}
            description {
                When the container is taller than the grid, the extra height goes to the rows in proportion to their weights. The value must not be negative.
            }
            example {
                frame .rwt
                grid rowconfigure .rwt all -weight 3
                frame .rwt.a
                grid .rwt.a
                grid rowconfigure .rwt .rwt.a -weight 4
                grid rowconfigure .rwt 0 -weight
            } 4
            error {grid rowconfigure .rwt 0 -weight -1} {invalid arg "-weight": should be non-negative} NONE
        }
    }
}
