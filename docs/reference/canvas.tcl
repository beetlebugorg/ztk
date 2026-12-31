# The widget reference: canvas. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command canvas {
    area canvas
    kind widget
    since 1.0.0-beta.1
    synopsis {canvas PATHNAME ?OPTION VALUE ...?}
    summary {Makes a canvas: an area for shapes, text, images, and widgets that a script draws and moves.}
    description {
        Makes a canvas widget with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. A script draws on a canvas with items. `create` makes an item, and gives its ID, an integer that no other item of the canvas has. Later items show above earlier items, and `raise` and `lower` change the order.

        The coordinates of the items are distances in the space of the canvas, with x to the right and y down. A scroll changes the part of that space in view, and `canvasx` and `canvasy` change a point of the window to a point of the canvas.

        Many widget commands take a TAGORID: an item ID, a tag, or an expression of tags. A tag is a name that a script gives to items with `-tags` or `addtag`. Each item has the tag `all`, and the item under the pointer has the tag `current`. An expression joins tags with `&&`, `||`, `^`, `!`, and parentheses, such as `{box && !round}`.

        The item types of Tk are `arc`, `bitmap`, `image`, `line`, `oval`, `polygon`, `rectangle`, `text`, and `window`. ztk adds `path`, `picture`, and `group` (see `create` and `group`). The sections below give the rules that the types share, then the options of each type of Tk.

        ### Coordinates and distances

        A coordinate or a distance is a number of pixels, or a number with a unit: `c` for centimeters, `i` for inches, `m` for millimeters, and `p` for points (1/72 inch), such as `2c`. The unit uses the `tk scaling` of the window. `coords` gives the coordinates in pixels, as numbers with a fraction.

        ### Tag expressions

        A TAGORID is an ID, a tag, or an expression of tags. In an expression, `&&` is and, `||` is or, `^` is exclusive or, `!` is not, and parentheses group the parts. ztk reads an expression from left to right, as Tk does: `&&` does not go before `||`. When the part before `&&` is false, or the part before `||` is true, that is the result, and the rest up to the closing parenthesis does not count. So `{a&&b||c}` is `{a&&(b||c)}`. Use parentheses to group an expression with more than one kind of operator. `all` gives each item only when it is the whole TAGORID: inside an expression it is a plain tag. A word in double quotes is a tag even when it looks like an operator. An item matches the expression when its tags make the expression true. A command that acts on one item takes the lowest matching item of the display list.

        ### The display list

        The items are in one list, the display list, from the bottom to the top. An item draws over the items below it. A new item goes to the top. `raise` and `lower` move items in the list, and `find all` gives the IDs in its order. A window item draws over each other item, as a child widget does in Tk.

        ### Indices

        A text item has an index for each character, and a line, a polygon, or a `path` has one for each coordinate. An index is a number from 0, `end` (after the last), `insert` (the insertion cursor of a text), `sel.first` and `sel.last` (the selection of a text), or `@X,Y` (the character or the coordinate nearest to that point of the canvas). With Tcl 9.1 an index of a text can also be an expression such as `end-1` or `2+3`. `index`, `insert`, `dchars`, `rchars`, `icursor`, and `select` take an index.

        ### Dash patterns

        `-dash` and its active and disabled forms take a list of numbers of pixels, the lengths of the dashes and the gaps in turn, such as `{6 4}`, or a text of the characters `.` `,` `-` `_` and space, such as `-.`, where each character is a dash and a gap of a length that follows the width of the line. `-dashoffset` starts the pattern that many pixels in. An empty value draws a solid line.

        ### Arrows

        `-arrow` of a line puts an arrowhead at the `first` point, the `last` point, `both`, or `none`. `-arrowshape {A B C}` gives its size: A is the length along the line from the tip to where the head meets the line, B the length from the tip to the back corners, and C the distance of the corners from the line.

        ### Cap and join styles

        `-capstyle` gives the ends of a line: `butt` stops at the point, `projecting` goes on half the width past it, and `round` puts a half circle there. `-joinstyle` gives the corners of a line or a polygon: `bevel` cuts the corner, `miter` makes a sharp point, and `round` makes a rounded corner.

        ### Smooth methods

        `-smooth` of a line or a polygon takes a boolean or a method. `true` or `bezier` draws a curve through the middle points of the segments, with a quadratic curve for each corner; `raw` takes the points as the control points of cubic curves, three for each curve. `-splinesteps` gives the count of straight segments for each curve, from 1 to 100.

        ### States

        `-state` of an item is `normal`, `disabled`, `hidden`, or empty, which takes the `-state` of the canvas. A hidden item does not draw and matches no point. A disabled item draws with its `-disabled` options and gets no event. An item under the pointer in the normal state is active, and draws with its `-active` options, such as `-activefill`. An empty `-active` or `-disabled` option takes the normal option.

        ### Bindings

        `bind` puts a binding of the mouse or of the keys on the items of a tag or an ID. A mouse event goes to the `current` item, the item under the pointer; a key event goes to the item of `focus`. `<Enter>` and `<Leave>` come when `current` changes. When an item has bindings for the same event on more than one of its tags, each of them runs: first the binding of `all`, then those of its other tags in the order of `-tags`, then the binding of its ID.

        ### The options of each type

        Each type has `-tags`, a list of tags, and `-state`. The options with an `-active` and a `-disabled` form are marked: such an option `-X` also has `-activeX` and `-disabledX`.

        | Type | Coordinates | Options |
        |---|---|---|
        | `arc` | The two corners of the box of its oval | `-start` and `-extent` in degrees; `-style` `pieslice`, `chord`, or `arc`; `-height` with Tcl 9.1; the options of a `rectangle` |
        | `bitmap` | One point | `-bitmap`*, `-foreground`*, `-background`*, `-anchor` |
        | `image` | One point | `-image`*, `-anchor` |
        | `line` | Two or more points | `-fill`*, `-width`*, `-dash`*, `-stipple`*, `-dashoffset`, `-offset`, `-arrow`, `-arrowshape`, `-capstyle`, `-joinstyle`, `-smooth`, `-splinesteps` |
        | `oval` | The two corners of its box | The options of a `rectangle` |
        | `polygon` | Three or more points | The options of a `rectangle`, with a `-fill` of black, and `-joinstyle`, `-smooth`, `-splinesteps` |
        | `rectangle` | Two corners | `-fill`*, `-outline`*, `-width`*, `-dash`*, `-stipple`*, `-outlinestipple`*, `-dashoffset`, `-offset`, `-outlineoffset` |
        | `text` | One point | `-text`, `-font`, `-fill`*, `-stipple`*, `-anchor`, `-justify`, `-width` (the wrap length, 0 for none), `-underline`, `-angle`, `-offset` |
        | `window` | One point | `-window`, `-width`, `-height`, `-anchor` |

        An option with * has an `-active` and a `-disabled` form. `-anchor` is `n`, `ne`, `e`, `se`, `s`, `sw`, `w`, `nw`, or `center`: the part of the item that is at its point. `-stipple` names a bitmap that masks the fill, and `-offset` moves the start of its pattern (see the widget option `-offset`).

        The parent of PATHNAME must exist, and PATHNAME must not. A canvas is a `Canvas` in CSS and for the option database.
    }
    returns {PATHNAME.}
    difference {`postscript` in the themes of ztk, or with `-dialect ztk`, writes ztk's own prolog and drawing: the page has the same place, size, and box as in Tk, but other PostScript procedures. In the themes of Tk it writes the form of Tk, except that a window item is absent, the straight edges of the outline of a pieslice or a chord are strokes, an image is a `colorimage`, and a stipple prints solid. `-dialect` is an addition of ztk. A text uses Helvetica, Times, or Courier, chosen from the family, unless `-fontmap` names a font.}
    difference {Items that keep the default black of Tk render with the text color of the theme, so they stay visible in the dark scheme. `itemcget` still gives `#000000`.}
    difference {A `create` that fails uses no ID. In Tk 8.6.16 the next item gets a higher ID.}
    difference {A tag expression has at most 256 levels of `!` and of parentheses. More give the error `too many nested levels in tag search expression`.}
    difference {The errors of the options `-width` and `-state` of the canvas have the `-errorcode` of other widgets, not the one of Tk. With Tcl 8.6, `scan mark` and `postscript -rotate` with a bad value give `TCL VALUE NUMBER`, where Tk gives `TCL VALUE INTEGER` and `TCL VALUE BOOLEAN`.}
    difference {`-insertborderwidth`, `-selectborderwidth`, `-highlightbackground`, and `-highlightcolor` are stored with no effect.}
    see {scrollbar frame {canvas create} {canvas itemconfigure} {canvas bind}}
    example {
        canvas .draw -width 200 -height 100
        .draw create rectangle 10 10 60 40 -fill red -tags box
        .draw create oval 70 10 120 60 -tags {box round}
        .draw find withtag box
    } {1 2}
    example {
        canvas .move
        .move create line 0 0 50 50 -width 2
        .move move 1 10 0
        .move coords 1
    } {10.0 0.0 60.0 50.0}
    example {winfo class [canvas .go]} Canvas
    error {canvas .x -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {
        canvas .twice
        canvas .twice
    } {window name "twice" already exists in parent} {TK VALUE WINDOW EXISTS}
    error {canvas .no.b} {bad window path name ".no"} {TK LOOKUP WINDOW .no} -note {The parent .no does not exist.}
    error {canvas} {wrong # args: should be "canvas pathName ?-option value ...?"} {TCL WRONGARGS}
    option -background {
        look {#fde68a #bfdbfe} -with {-width 120 -height 60}
        value COLOR
        type color
        default {#d9d9d9}
        dbname background
        dbclass Background
        summary {The background color of the canvas.}
        description {
            The color behind the content. `-bg` is the same option. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            canvas .background -background {#336699}
            .background cget -background
        } {#336699}
        error {canvas .background2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -borderwidth {
        look {0 1 4} -with {-width 120 -height 60 -relief solid}
        value DISTANCE
        type {screen distance}
        default 0
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border of the canvas.}
        description {
            The width of the border around the canvas. `-bd` is the same option. A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            canvas .borderwidth -borderwidth 4
            .borderwidth cget -borderwidth
        } 4
        error {canvas .borderwidth2 -borderwidth x} {bad screen distance "x"} {TK VALUE FRACTIONAL_PIXELS} -tcl 8.6
        error {canvas .borderwidth2 -borderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -closeenough {
        value DISTANCE
        type number
        default 1
        dbname closeEnough
        dbclass CloseEnough
        summary {How near the pointer must be to an item to be over it.}
        description {
            The pointer is over an item, for the `current` tag and the bindings of items, when it is at most this many pixels from the item.
        }
        example {
            canvas .closeenough -closeenough 2.5
            .closeenough cget -closeenough
        } 2.5
        error {canvas .closeenough2 -closeenough x} {expected floating-point number but got "x"} {TCL VALUE NUMBER}
    }
    option -confine {
        value BOOLEAN
        type boolean
        default 1
        dbname confine
        dbclass Confine
        summary {Whether the view stays inside the scroll region.}
        description {
            A true value, the default, keeps the view of `xview` and `yview` inside `-scrollregion`. With a false value the view can leave the region.
        }
        example {
            canvas .confine -confine 0
            .confine cget -confine
        } 0
        error {canvas .confine2 -confine maybe} {expected boolean value but got "maybe"} {TCL VALUE BOOLEAN} -tcl 8.6
        error {canvas .confine2 -confine maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -cursor {
        value CURSOR
        type {cursor name}
        default {}
        dbname cursor
        dbclass Cursor
        summary {The shape of the pointer over the canvas.}
        description {
            A cursor name of Tk, such as `hand2` or `xterm`. A value that starts with `@` names a file. An empty value uses the cursor of the parent.
        }
        example {
            canvas .cursor -cursor hand2
            .cursor cget -cursor
        } hand2
        error {canvas .cursor2 -cursor nocursor} {bad cursor spec "nocursor"} {TK VALUE CURSOR}
    }
    option -height {
        look {40 60} -with {-width 120}
        value DISTANCE
        type {screen distance}
        default 7c
        dbname height
        dbclass Height
        summary {The height that the canvas asks for.}
        description {
            The height of the area of the items, with no border. The default is 7 centimeters.
        }
        example {
            canvas .height -height 4
            .height cget -height
        } 4
        error {canvas .height2 -height x} {bad screen distance "x"} {TK VALUE FRACTIONAL_PIXELS} -tcl 8.6
        error {canvas .height2 -height x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -highlightbackground {
        value COLOR
        type color
        default {#d9d9d9}
        dbname highlightBackground
        dbclass HighlightBackground
        summary {The color of the focus ring while the canvas has no focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the canvas does not have the focus. ztk stores the value with no effect.
        }
        example {
            canvas .highlightbackground -highlightbackground {#336699}
            .highlightbackground cget -highlightbackground
        } {#336699}
        error {canvas .highlightbackground2 -highlightbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightcolor {
        value COLOR
        type color
        default {#000000}
        dbname highlightColor
        dbclass HighlightColor
        summary {The color of the focus ring while the canvas has the focus, in the look of Tk on X11.}
        description {
            The color of the highlight ring of `-highlightthickness` while the canvas has the focus. ztk stores the value with no effect.
        }
        example {
            canvas .highlightcolor -highlightcolor {#336699}
            .highlightcolor cget -highlightcolor
        } {#336699}
        error {canvas .highlightcolor2 -highlightcolor nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -highlightthickness {
        value DISTANCE
        type {screen distance}
        default 1
        dbname highlightThickness
        dbclass HighlightThickness
        summary {The width of the focus ring, in the look of Tk on X11.}
        description {
            The width of the ring around the canvas that shows the focus. The modern theme draws the focus with the stylesheet.
        }
        example {
            canvas .highlightthickness -highlightthickness 4
            .highlightthickness cget -highlightthickness
        } 4
        error {canvas .highlightthickness2 -highlightthickness x} {bad screen distance "x"} {TK VALUE FRACTIONAL_PIXELS} -tcl 8.6
        error {canvas .highlightthickness2 -highlightthickness x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -insertbackground {
        value COLOR
        type color
        default {#000000}
        dbname insertBackground
        dbclass Foreground
        summary {The color of the insertion cursor of a text item.}
        description {
            The color of the bar that marks the place of the next typed character.
        }
        example {
            canvas .insertbackground -insertbackground {#336699}
            .insertbackground cget -insertbackground
        } {#336699}
        error {canvas .insertbackground2 -insertbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -insertborderwidth {
        value DISTANCE
        type {screen distance}
        default 0
        dbname insertBorderWidth
        dbclass BorderWidth
        summary {The width of the border of the insertion cursor.}
        description {
            In Tk, the insertion cursor can have a 3-D border of this width. ztk stores the value with no effect.
        }
        example {
            canvas .insertborderwidth -insertborderwidth 4
            .insertborderwidth cget -insertborderwidth
        } 4
        error {canvas .insertborderwidth2 -insertborderwidth x} {bad screen distance "x"} {TK VALUE FRACTIONAL_PIXELS} -tcl 8.6
        error {canvas .insertborderwidth2 -insertborderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -insertofftime {
        value N
        type integer
        default 300
        dbname insertOffTime
        dbclass OffTime
        summary {The time in milliseconds that the insertion cursor of a text item is hidden in each blink.}
        description {
            0 stops the blink, and the cursor stays on.
        }
        example {
            canvas .insertofftime -insertofftime 5
            .insertofftime cget -insertofftime
        } 5
        error {canvas .insertofftime2 -insertofftime x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {canvas .insertofftime2 -insertofftime x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -insertontime {
        value N
        type integer
        default 600
        dbname insertOnTime
        dbclass OnTime
        summary {The time in milliseconds that the insertion cursor of a text item shows in each blink.}
        description {
            The cursor blinks only while the canvas has the focus and `-insertofftime` is more than 0.
        }
        example {
            canvas .insertontime -insertontime 5
            .insertontime cget -insertontime
        } 5
        error {canvas .insertontime2 -insertontime x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
        error {canvas .insertontime2 -insertontime x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
    }
    option -insertwidth {
        value DISTANCE
        type {screen distance}
        default 2
        dbname insertWidth
        dbclass InsertWidth
        summary {The width of the insertion cursor of a text item.}
        description {
            A distance is a count of pixels, or a number with `c`, `i`, `m`, or `p` for centimeters, inches, millimeters, or points.
        }
        example {
            canvas .insertwidth -insertwidth 4
            .insertwidth cget -insertwidth
        } 4
        error {canvas .insertwidth2 -insertwidth x} {bad screen distance "x"} {TK VALUE FRACTIONAL_PIXELS} -tcl 8.6
        error {canvas .insertwidth2 -insertwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -offset {
        value OFFSET
        type string
        default {0,0}
        dbname offset
        dbclass Offset
        summary {The origin of the stipple patterns of the items.}
        description {
            In Tk, the value is `X,Y`, `#X,Y`, or an anchor such as `nw`. ztk stores the value with no effect, because it draws no stipple.
        }
        example {
            canvas .offset -offset {4,4}
            .offset cget -offset
        } {4,4}
        noerrors {ztk stores each value with no check. Tk 8.6.16 gives the error `bad offset` for a value of another form.}
    }
    option -relief {
        look {flat raised sunken groove ridge solid} -with {-width 120 -height 60 -borderwidth 4}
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
            canvas .relief -relief groove
            .relief cget -relief
        } groove
        error {canvas .relief2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TK VALUE RELIEF} -tcl 8.6
        error {canvas .relief2 -relief bumpy} {bad relief "bumpy": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief bumpy} -tcl 9.1
    }
    option -scrollregion {
        value LIST
        type string
        default {}
        dbname scrollRegion
        dbclass ScrollRegion
        summary {The area of the canvas that the scrollbars can reach.}
        description {
            A list of four distances: the left, the top, the right, and the bottom of the area. `xview` and `yview` give fractions of this area. An empty value uses no scroll region.
        }
        example {
            canvas .scrollregion -scrollregion {0 0 1000 800}
            .scrollregion cget -scrollregion
        } {0 0 1000 800}
        error {canvas .scrollregion2 -scrollregion {1 2}} {bad scrollRegion "1 2"} {TK CANVAS SCROLL_REGION}
    }
    option -selectbackground {
        value COLOR
        type color
        default {#c3c3c3}
        dbname selectBackground
        dbclass Foreground
        summary {The background color of the selected text of a text item.}
        description {
            The color behind the characters of the selection. A color is a name such as `red`, or `#RGB`, `#RRGGBB`, or `#RRRRGGGGBBBB`.
        }
        example {
            canvas .selectbackground -selectbackground {#336699}
            .selectbackground cget -selectbackground
        } {#336699}
        error {canvas .selectbackground2 -selectbackground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -selectborderwidth {
        value DISTANCE
        type {screen distance}
        default 1
        dbname selectBorderWidth
        dbclass BorderWidth
        summary {The width of the border around the selected text of a text item.}
        description {
            In Tk, the selection can have a 3-D border of this width. ztk stores the value with no effect.
        }
        example {
            canvas .selectborderwidth -selectborderwidth 4
            .selectborderwidth cget -selectborderwidth
        } 4
        error {canvas .selectborderwidth2 -selectborderwidth x} {bad screen distance "x"} {TK VALUE FRACTIONAL_PIXELS} -tcl 8.6
        error {canvas .selectborderwidth2 -selectborderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -selectforeground {
        value COLOR
        type color
        default {#000000}
        dbname selectForeground
        dbclass Background
        summary {The color of the selected text of a text item.}
        description {
            The color of the characters of the selection.
        }
        example {
            canvas .selectforeground -selectforeground {#336699}
            .selectforeground cget -selectforeground
        } {#336699}
        error {canvas .selectforeground2 -selectforeground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -state {
        value WORD
        type state
        default normal
        dbname state
        dbclass State
        summary {The default state of the items.}
        description {
            `disabled` makes each item with no state of its own use its disabled options and ignore the events of the pointer. An item can set its own `-state`.
        }
        values {normal disabled}
        example {
            canvas .state -state disabled
            .state cget -state
        } disabled
        error {canvas .state2 -state bogus} {bad state value "bogus": must be normal or disabled} {TK VALUE STATE} -tcl 8.6
        error {canvas .state2 -state bogus} {bad state value "bogus": must be normal or disabled} {TK VALUE STATE} -tcl 9.1
    }
    option -takefocus {
        value TEXT
        type string
        default {}
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key can move the focus to the canvas.}
        description {
            `1` puts the canvas in the order of the Tab key, and `0` leaves it out. An empty value uses the default rule of Tk for the widget. In Tk the value can also be a script, and its result is the answer. ztk stores each value with no check.
        }
        example {
            canvas .takefocus -takefocus 1
            .takefocus cget -takefocus
        } 1
        noerrors {ztk stores each value of the option with no check.}
    }
    option -width {
        look {80 120} -with {-height 60}
        value DISTANCE
        type {screen distance}
        default 10c
        dbname width
        dbclass Width
        summary {The width that the canvas asks for.}
        description {
            The width of the area of the items, with no border. The default is 10 centimeters.
        }
        example {
            canvas .width -width 4
            .width cget -width
        } 4
        error {canvas .width2 -width x} {bad screen distance "x"} {TK VALUE FRACTIONAL_PIXELS} -tcl 8.6
        error {canvas .width2 -width x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -xscrollcommand {
        value SCRIPT
        type script
        default {}
        dbname xScrollCommand
        dbclass ScrollCommand
        summary {A command prefix that the canvas calls when its horizontal view changes.}
        description {
            The canvas calls the prefix with two fractions, the first and the last visible part of the content, from 0 to 1. The usual value is `{.sb set}` for a scrollbar `.sb`.
        }
        example {
            canvas .xscrollcommand -xscrollcommand {set ::done 1}
            .xscrollcommand cget -xscrollcommand
        } {set ::done 1}
        noerrors {ztk stores each value of the option with no check.}
    }
    option -xscrollincrement {
        value DISTANCE
        type {screen distance}
        default 0
        dbname xScrollIncrement
        dbclass ScrollIncrement
        summary {The step of a horizontal scroll by units.}
        description {
            `xview scroll N units` moves the view by N times this distance. 0 or less makes the step a tenth of the width of the canvas.
        }
        example {
            canvas .xscrollincrement -xscrollincrement 4
            .xscrollincrement cget -xscrollincrement
        } 4
        error {canvas .xscrollincrement2 -xscrollincrement x} {bad screen distance "x"} {TK VALUE FRACTIONAL_PIXELS} -tcl 8.6
        error {canvas .xscrollincrement2 -xscrollincrement x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -yscrollcommand {
        value SCRIPT
        type script
        default {}
        dbname yScrollCommand
        dbclass ScrollCommand
        summary {A command prefix that the canvas calls when its vertical view changes.}
        description {
            The canvas calls the prefix with two fractions, the first and the last visible part of the content, from 0 to 1. The usual value is `{.sb set}` for a scrollbar `.sb`.
        }
        example {
            canvas .yscrollcommand -yscrollcommand {set ::done 1}
            .yscrollcommand cget -yscrollcommand
        } {set ::done 1}
        noerrors {ztk stores each value of the option with no check.}
    }
    option -yscrollincrement {
        value DISTANCE
        type {screen distance}
        default 0
        dbname yScrollIncrement
        dbclass ScrollIncrement
        summary {The step of a vertical scroll by units.}
        description {
            `yview scroll N units` moves the view by N times this distance. 0 or less makes the step a tenth of the height of the canvas.
        }
        example {
            canvas .yscrollincrement -yscrollincrement 4
            .yscrollincrement cget -yscrollincrement
        } 4
        error {canvas .yscrollincrement2 -yscrollincrement x} {bad screen distance "x"} {TK VALUE FRACTIONAL_PIXELS} -tcl 8.6
        error {canvas .yscrollincrement2 -yscrollincrement x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -zoom {
        since 1.0.0-beta.15
        value NUMBER
        type number
        default 1
        dbname zoom
        dbclass Zoom
        summary {The scale from canvas units to logical pixels.}
        description {
            At a zoom of 2, an item of 10 canvas units is 20 pixels in the window, and its strokes are twice as wide. A change keeps the canvas point at the top-left corner of the window. `xview`, `yview`, the scroll region, and the scroll commands count in canvas units: the window shows a part of the region of its width divided by the zoom. `canvasx` and `canvasy` divide by the zoom. `%x` and `%y` of an event stay window pixels; `bbox` and `coords` stay canvas units. From 1/64 to 64. `PATHNAME view zoom` multiplies the zoom around a point.

            While the zoom changes, the canvas draws the shapes of its last paint scaled, and paints the items at the new zoom when the zoom rests for 150 ms.
        }
        see {{canvas view} {canvas canvasx}}
        example {
            canvas .zoom -zoom 2
            .zoom canvasx 100
        } 50.0
        error {canvas .zoom2 -zoom 0} {bad zoom "0.0": must be from 0.015625 to 64} {NONE}
    }

    option -grid {
        since 1.0.0-beta.19
        value {DX ?DY? ?X0 Y0?}
        type list
        default {}
        dbname grid
        dbclass Grid
        summary {The grid of `snap`, in canvas units.}
        description {
            The points of the grid are X0 + i * DX and Y0 + j * DY. DY is DX when it is not given, and the origin is 0 0. The steps must be above 0. The empty value is no grid. The grid does not draw: an app draws its lines with items, for example in a locked layer.

            With a grid, `snap` has the target `grid`: the nearest point of the grid, at any distance. It ranks after the targets of the items and the smart guides, and before `nearest`, so a point near a shape snaps to the shape, and a point in empty space snaps to the grid. A smart guide that lines up one axis leaves the other axis on the grid. `ztk::canvas select -snap` and `ztk::canvas drag -snap` move a box onto the grid the same way.
        }
        see {{canvas snap} {ztk::canvas}}
        example {
            canvas .gr -grid 10
            .gr create rectangle 100 100 140 140
            list [dict get [.gr snap 37 52] kind] [dict get [.gr snap 37 52] x] [dict get [.gr snap 101 99] kind] [lrange [.gr snap 63 141 -smart edge] 0 3]
        } {grid 40.0 corner {x 60.0 y 140.0}}
        error {canvas .gr2 -grid 0} {bad grid "0": must be dx ?dy? ?x0 y0? with steps above 0} {NONE}
    }

    subcommand addtag {
        synopsis {PATHNAME addtag TAG SEARCH ?ARG ...?}
        summary {Adds TAG to each item that a search finds.}
        description {
            SEARCH and its arguments are the forms of `find`: `above`, `all`, `below`, `closest`, `enclosed`, `overlapping`, and `withtag`. Each item that the search finds gets the tag TAG.
        }
        returns {An empty string.}
        see {{canvas find} {canvas dtag} {canvas gettags}}
        example {
            canvas .at
            .at create rectangle 0 0 10 10
            .at addtag shape all
            .at gettags 1
        } shape
        error {canvas .at2; .at2 addtag x bogus} {bad search command "bogus": must be above, all, below, closest, enclosed, overlapping, or withtag} {TCL LOOKUP INDEX {search command} bogus}
        error {canvas .at3; .at3 addtag} {wrong # args: should be ".at3 addtag tag searchCommand ?arg ...?"} {TCL WRONGARGS}
    }

    subcommand bbox {
        synopsis {PATHNAME bbox TAGORID ?TAGORID ...?}
        summary {Gives the box around the items.}
        description {
            Gives the left, the top, the right, and the bottom of a box that holds each item of each TAGORID, in integer canvas coordinates. The box can be a little larger than the items. The box of a group holds the items under it that are not hidden, and an empty group has no box. With no item, gives an empty string.
        }
        returns {A list of four integers, or an empty string.}
        see {{canvas coords}}
        example {
            canvas .bb
            .bb create rectangle 10 10 50 30
            .bb bbox 1
        } {9 9 51 31}
        example {
            canvas .bb2
            .bb2 bbox all
        } {}
        error {canvas .bb3; .bb3 bbox} {wrong # args: should be ".bb3 bbox tagOrId ?tagOrId ...?"} {TCL WRONGARGS}
    }

    subcommand bulk {
        synopsis {PATHNAME bulk create TYPE COORDS ?-stride N? ?OPTION VALUE ...?}
        synopsis {PATHNAME bulk configure IDS ?OPTION LIST ...?}
        summary {Makes or configures many items with one command.}
        description {
            `bulk create` makes one item of TYPE for each N numbers of the list COORDS, each with the same options, and gives the ids of the first and the last item. N is 4 by default, 6 for a polygon, and 2 for a text, an image, a bitmap, a window, and a picture. The items share one parsed style and one tag set, so 100,000 rectangles take about one tenth of the time of 100,000 `create` commands. A `path` item takes its own path data, so `bulk create` does not make one. The options are checked once, on the first item.

            `bulk configure` gives item K of the list IDS the value K of each LIST. Each list has one value for each id. Each id is checked first, so a bad id changes no item.

            With `changes on`, each item counts as a `create` or a `config` change.
        }
        returns {`bulk create`: the first and the last id. `bulk configure`: an empty string.}
        see {{canvas create} {canvas itemconfigure}}
        example {
            canvas .bk
            .bk bulk create rectangle {0 0 8 8 10 0 18 8 20 0 28 8} -fill red -tags cell
        } {1 3}
        example {
            canvas .bk2
            .bk2 bulk create text {10 10 10 30} -text hi
            .bk2 bulk configure {1 2} -text {first second}
            list [.bk2 itemcget 1 -text] [.bk2 itemcget 2 -text]
        } {first second}
        error {canvas .bk3; .bk3 bulk create line {0 0 5 5 1}} {5 coordinates are not a whole count of items of 4} {NONE}
        error {canvas .bk4; .bk4 create line 0 0 1 1; .bk4 bulk configure {1} -fill {red blue}} {the list of "-fill" has 2 values for 1 items} {NONE}
        option -stride {
            type {integer}
            summary {Sets the count of numbers of COORDS for each item.}
        }
    }

    subcommand bind {
        synopsis {PATHNAME bind TAGORID ?SEQUENCE? ?SCRIPT?}
        summary {Binds a script to an event on the items of a tag or an ID.}
        description {
            With SEQUENCE and SCRIPT, runs SCRIPT when the event of SEQUENCE happens on an item of TAGORID, as `bind` does for a widget. A SCRIPT that starts with `+` adds to the old script, and an empty SCRIPT removes the binding. With SEQUENCE only, gives its script. With no SEQUENCE, gives the sequences that TAGORID has.

            The events of the pointer go to the item under the pointer, with the tag `current`. The events of the keys go to the item of `focus`.
        }
        returns {A script, a list of sequences, or an empty string.}
        see {{canvas focus}}
        example {
            canvas .bi
            .bi create rectangle 0 0 10 10 -tags box
            .bi bind box <Button-1> {set ::clicked 1}
            .bi bind box
        } <Button-1>
        error {canvas .bi2; .bi2 bind} {wrong # args: should be ".bi2 bind tagOrId ?sequence? ?command?"} {TCL WRONGARGS}
    }

    subcommand canvasx {
        synopsis {PATHNAME canvasx SCREENX ?GRID?}
        summary {Changes an x of the window to an x of the canvas.}
        description {
            Gives the x coordinate of the canvas at the x SCREENX of the window, with the scroll and the `-zoom` of the view. With GRID, rounds the result to a multiple of GRID.
        }
        returns {A number.}
        see {{canvas canvasy}}
        example {
            canvas .cx
            .cx canvasx 13 5
        } 15.0
        error {canvas .cx2; .cx2 canvasx x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {canvas .cx2; .cx2 canvasx x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
        error {canvas .cx3; .cx3 canvasx} {wrong # args: should be ".cx3 canvasx screenx ?gridspacing?"} {TCL WRONGARGS}
    }

    subcommand canvasy {
        synopsis {PATHNAME canvasy SCREENY ?GRID?}
        summary {Changes a y of the window to a y of the canvas.}
        description {
            Gives the y coordinate of the canvas at the y SCREENY of the window, with the scroll and the `-zoom` of the view. With GRID, rounds the result to a multiple of GRID.
        }
        returns {A number.}
        see {{canvas canvasx}}
        example {
            canvas .cy -scrollregion {0 0 1000 1000}
            .cy yview moveto 0.5
            expr {[.cy canvasy 0] > 0}
        } 1
        error {canvas .cy2; .cy2 canvasy} {wrong # args: should be ".cy2 canvasy screeny ?gridspacing?"} {TCL WRONGARGS}
    }

    subcommand coords {
        synopsis {PATHNAME coords TAGORID ?X Y ...?}
        synopsis {PATHNAME coords TAGORID {X Y ...}}
        summary {Gives or sets the coordinates of an item.}
        description {
            With no coordinates, gives the coordinates of the first item of TAGORID. With coordinates, as words or as one list, replaces the coordinates of the item. The count of the numbers must suit the type of the item.
        }
        returns {A list of numbers, or an empty string.}
        see {{canvas move} {canvas create}}
        example {
            canvas .co
            .co create rectangle 10 10 50 30
            .co coords 1 0 0 20 20
            .co coords 1
        } {0.0 0.0 20.0 20.0}
        example {
            canvas .co2
            .co2 coords 99
        } {} -note {No item has the ID 99.}
        error {canvas .co3; .co3 coords} {wrong # args: should be ".co3 coords tagOrId ?x y x y ...?"} {TCL WRONGARGS}
    }

    subcommand create {
        synopsis {PATHNAME create TYPE X Y ?X Y ...? ?OPTION VALUE ...?}
        synopsis {PATHNAME create group ?OPTION VALUE ...?}
        summary {Makes an item of TYPE and gives its ID.}
        description {
            Makes a new item above the other items. The coordinates can be words or one list. Each type has its count of coordinates and its options:

            - `line`: two or more points. `-fill`, `-width`, `-dash`, `-arrow` (`none`, `first`, `last`, or `both`), `-arrowshape`, `-capstyle`, `-joinstyle`, `-smooth`, and `-splinesteps`.
            - `rectangle` and `oval`: two corners. `-fill`, `-outline`, `-width`, and `-dash`.
            - `polygon`: three or more points. `-fill`, `-outline`, `-width`, `-joinstyle`, `-smooth`, and `-splinesteps`.
            - `arc`: two corners of the oval of the arc. `-start` and `-extent` in degrees, `-style` (`pieslice`, `chord`, or `arc`), and the options of an oval. With Tcl 9.1, `-height DISTANCE` makes an arc of a circle from a chord: the arc passes DISTANCE from the middle of the chord, clockwise when DISTANCE is positive and anticlockwise when it is negative, and 0 changes nothing. The chord is the two points of the `create` or of the last `coords`, in `create` and in each later `itemconfigure`; a `move` or a `scale` does not change it, as in Tk 9.1. The points then become the box of the circle, and the arc gets its `-start` and `-extent`. `itemcget -height` always gives 0.0, as in Tk 9.1.
            - `text`: one point. `-text`, `-font`, `-fill`, `-anchor`, `-justify`, `-width` for the wrap length, `-underline`, and `-angle`, the degrees that the text turns anticlockwise around its anchor; the box, `find`, `closest`, and `index @x,y` follow the turn.
            - `image`: one point. `-image` and `-anchor`.
            - `bitmap`: one point. `-bitmap`, `-foreground`, `-background`, and `-anchor`.
            - `window`: one point. `-window` for a child widget of the canvas, `-width`, `-height`, and `-anchor`.
            - `path`, a type of ztk: one word of path data of SVG in place of the points, such as `{M 0 0 C 10 20 30 20 40 0 Z}`, with the commands `M L H V C S Q T A Z` and their relative forms. `-fill`, `-outline`, `-width`, `-dash`, `-capstyle`, `-joinstyle`, `-fillrule` (`nonzero` or `evenodd`), `-miterlimit`, and `-d`, the path data. The coordinates of a path are the points of its data: the control points and the end points of its curves, and only the end point of an arc. `itemcget -d` gives the data after a `move`, a `scale`, a `rotate`, or an `insert`. A prefix of `path` that is also a prefix of a type of Tk names the type of Tk.
            - `picture`, a type of ztk: one point. `-picture`, the name of a picture of `ztk::draw`. The picture draws with its point 0 0 at the point of the item. The picture keeps its triangles, so a move, a scroll, or a `-transform` of the item makes no new triangles. The box of the item is the box of the picture. A change of the picture shows at the next frame.

            - `group`, a type of ztk: no coordinates. A group holds other items and does not draw. Its only options are `-tags` and `-state` (see `group`).

            With `-parent GROUP`, the new item goes to the top of that group, in the layer of the group. GROUP is a TAGORID, and its first match that is a group counts. An empty GROUP is the same as no `-parent`. `-parent` is an option of `create` and of `bulk create` only: `group add` and `group remove` change the group of an item.

            Each type but a window and a group has the options of ztk `-transform` (see `transform`) and `-clip TAGORID`: the shape of the first item that matches clips the item, and that item does not draw while it is a clip; with no match the item draws whole. The clip has two limits for now: its edge has no band of anti-aliasing, and a text, an image, or a bitmap is cut by the box of the clip only. A clip does not cut `find` or the bindings yet. Each shape (`line`, `rectangle`, `oval`, `polygon`, `arc`, and `path`) has the paint options of ztk: `-opacity`, the opacity of the item from 0 to 1; `-fillopacity` and `-strokeopacity`, the opacity of the fill and of the outline (of a line: of its `-fill`); `-fills` and `-strokes`, lists of paint layers (see `paint`); `-miterlimit`, a number of 1 or more, default 10: a corner with the join `miter` whose point is longer than this number times the width of the outline is cut off, as with `bevel`; and `-strokescale`, a boolean, default 1: with 0 the width of the outline stays in window pixels at each zoom of the view, for the marks of an editor, and `bbox` follows the zoom. A text item has `-opacity`, `-fillopacity`, and `-spans`. The full list of `itemconfigure` has an option of ztk of a type of Tk only after a script sets it.

            `-spans LIST`, an option of ztk of a text item (since 1.0.0-beta.28), gives parts of the text a style. Each element of LIST is one span: its text (in braces of its own when it has a space), then any of `font FONT`, `fill COLOR`, `underline BOOLEAN`, and `baseline DISTANCE`, which moves the text up by DISTANCE, or down for a negative one. A span with no `font` or `fill` has the `-font` or the `-fill` of the item, and an empty `fill` draws no text. `-text` then gives the joined text, and `index`, `insert`, `dchars`, `select`, and `icursor` count its characters. An insert gets the style of the character before it, and an insert at the start the style of the first span. A span with no text goes away, but when the item has no text at all, the first span stays for the next insert. The height of each line holds the fonts and the base lines of its spans. An `-activefill` or `-disabledfill` that shows replaces the `fill` of each span. A new `-text` or an empty LIST drops the spans.

            A text item draws along the path of another item with the options of ztk `-along`, `-alongoffset`, `-alongalign`, and `-alongnormal` (since 1.0.0-beta.28):

            - `-along TAGORID`: the first item of TAGORID is the base line, with its `-transform`. It is a `path`, a `line`, a `polygon`, an `arc`, an `oval`, or a `rectangle`, and it can be hidden. A change of its shape, or of the item that TAGORID finds, moves the text. An empty value, the default, turns it off. With the tag `current`, give the text `-state disabled`: else the text can take the pointer from its own base line. With no such item, the text does not draw and has no `bbox`. When `ztk::animate` moves the base line, the text follows at each tick of the animation clock and not in the render thread. A path of the length 0 does the same, which is a choice of ztk: the rules of SVG that ztk follows do not name this case.
            - `-alongoffset D`: the place of the text on the path, as a distance from the start of the path, or as `N%` of its length. 0 by default. The value can be negative or larger than the length, such as `150%`. The horizontal part of `-anchor` tells which part of the text is there: the start with `w`, the middle with `center`, and the end with `e`. For text from right to left, `w` is still the left edge, which is the end of the text. A text with the default anchor and the offset 0 thus shows its second half; use `-anchor w`, or `-alongoffset 50%`.
            - `-alongalign tangent` turns each glyph to the direction of the path, the default. `-alongalign none` keeps each glyph upright.
            - `-alongnormal D` moves the base line of the text off the path, to the side of the tops of the glyphs, or to the other side with a negative D.

            `move` slides the text on its path. `moveto` slides it by the distance from the corner of its box to the point, so the text does not end at the point.

            A glyph shows when its middle is on the path. On a closed path, such as an oval, the text goes on past the end, for at most one turn. An item of several subpaths is one path with the sum of their lengths, and the text does not go on past its end. The text reads in the direction of the path, and `path reverse` turns a path the other way. Each next line of a text is one line height under the line before it. The item keeps its coordinates, and `-angle` has no effect. `bbox`, `find`, `index @x,y`, the selection, and the insert cursor follow the glyphs. A text with `-spans` keeps the font, the fill, the underline, and the base line of each span on the path. `svg` writes a `textPath` for each line, or for each span of a line, and `pdf` and `postscript` write each glyph at its place.

            Each type has `-tags` and `-state` (`normal`, `disabled`, or `hidden`). The types with colors also have `-active` and `-disabled` forms of their options, such as `-activefill`, for the active and the disabled states. `itemconfigure` lists the full options of an item.
        }
        returns {The ID of the new item.}
        see {{canvas itemconfigure} {canvas delete} {canvas coords}}
        example {
            canvas .cr
            .cr create line 0 0 100 100 -arrow last -width 2
        } 1
        example {
            canvas .cr2
            .cr2 create text 20 20 -text Hello -anchor nw
            .cr2 type 1
        } text
        example {
            canvas .cr7
            ztk::draw create cr7pic
            ztk::draw text cr7pic 0 20 Label -font {Helvetica 12}
            ztk::draw stroke cr7pic {M 0 30 L 40 30} -width 2
            .cr7 create picture 10 10 -picture cr7pic -tags p
            .cr7 bbox p
        } {9 14 52 41}
        example {
            canvas .cr8
            .cr8 create text 20 20 -anchor nw -spans {{{Total: }} {42 font {Helvetica 18 bold} fill red}}
            .cr8 insert 1 end 0
            .cr8 itemcget 1 -text
        } {Total: 420}
        example {.cr8 itemcget 1 -spans} {{{Total: }} {420 font {Helvetica 18 bold} fill red}}
        error {canvas .cr9; .cr9 create text 0 0 -spans {{a size 3}}} {bad span option "size": must be baseline, fill, font, or underline} {NONE}
        example {
            canvas .cr11
            .cr11 create line 0 50 200 50 -tags base
            .cr11 create text 0 0 -text "On the line" -along base -alongoffset 50% -tags label
            set box [.cr11 bbox label]
            .cr11 move base 0 30
            list [expr {[lindex [.cr11 bbox label] 1] - [lindex $box 1]}] [.cr11 coords label]
        } {30 {0.0 0.0}}
        error {canvas .cr12; .cr12 create text 0 0 -alongoffset x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {canvas .cr13; .cr13 create text 0 0 -alongalign up} {bad alignment "up": must be none or tangent} {NONE}
        example {
            canvas .cr14
            .cr14 create group -tags house
            .cr14 create rectangle 0 20 40 50 -parent house
            .cr14 group children house
        } 2
        error {canvas .cr15; .cr15 create line 0 0 9 9 -tags a; .cr15 create line 0 0 9 9 -parent a} {"a" is not a group} NONE
        error {canvas .cr3; .cr3 create bogus 1 2} {unknown or ambiguous item type "bogus"} {TK LOOKUP CANVAS_ITEM_TYPE bogus}
        error {canvas .cr4; .cr4 create rectangle 1 2} {wrong # coordinates: expected 0 or 4, got 2} {TK CANVAS COORDS RECTANGLE}
        error {canvas .cr5; .cr5 create line 0 0 10 10 -arrow sideways} {bad arrow spec "sideways": must be none, first, last, or both} {TK CANVAS ARROW}
        error {canvas .cr6; .cr6 create line 1 2 3 4 -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    }

    subcommand dchars {
        synopsis {PATHNAME dchars TAGORID FIRST ?LAST?}
        summary {Deletes characters of a text item, or points of a line, a polygon, or a path.}
        description {
            For a text item, deletes the characters from the index FIRST to the index LAST, both included. For a line or a polygon, deletes the coordinates from FIRST to LAST, where each number is one coordinate. With no LAST, deletes one character or one coordinate.

            For a `path`, FIRST and LAST name points as for a polygon. A segment that loses its end point goes away. A cubic curve that loses one control point becomes a quadratic curve, and a curve that loses each control point becomes a line. A subpath that loses its start begins at the end of its next segment.
        }
        returns {An empty string.}
        see {{canvas insert} {canvas index}}
        example {
            canvas .dc
            .dc create text 10 10 -text abcdef
            .dc dchars 1 1 2
            .dc itemcget 1 -text
        } adef
        error {canvas .dc2; .dc2 dchars} {wrong # args: should be ".dc2 dchars tagOrId first ?last?"} {TCL WRONGARGS}
    }

    subcommand delete {
        synopsis {PATHNAME delete ?TAGORID ...?}
        summary {Deletes the items of each TAGORID.}
        description {
            Deletes each item of each TAGORID, with its bindings. A group goes with each item under it, and `group ungroup` keeps them. A TAGORID with no item is not an error.
        }
        returns {An empty string.}
        see {{canvas create}}
        example {
            canvas .de
            .de create rectangle 0 0 10 10
            .de create oval 0 0 10 10
            .de delete 1
            .de find all
        } 2
        noerrors {`delete` gives no error for a TAGORID with no item.}
    }

    subcommand dtag {
        synopsis {PATHNAME dtag TAGORID ?TAG?}
        summary {Removes a tag from the items of TAGORID.}
        description {
            Removes TAG from each item of TAGORID. With no TAG, removes the tag TAGORID itself.
        }
        returns {An empty string.}
        see {{canvas addtag} {canvas gettags}}
        example {
            canvas .dt
            .dt create oval 0 0 10 10 -tags {a b}
            .dt dtag 1 a
            .dt gettags 1
        } b
        error {canvas .dt2; .dt2 dtag} {wrong # args: should be ".dt2 dtag tagOrId ?tagToDelete?"} {TCL WRONGARGS}
    }

    subcommand find {
        synopsis {PATHNAME find above TAGORID}
        synopsis {PATHNAME find all}
        synopsis {PATHNAME find below TAGORID}
        synopsis {PATHNAME find closest X Y ?HALO? ?START?}
        synopsis {PATHNAME find enclosed X1 Y1 X2 Y2}
        synopsis {PATHNAME find overlapping X1 Y1 X2 Y2}
        synopsis {PATHNAME find withtag TAGORID}
        summary {Gives the IDs of the items that a search finds.}
        description {
            Gives the IDs in the order of the display, from the lowest item to the highest:

            - `above` and `below`: the item just above or below the highest item of TAGORID.
            - `all`: each item.
            - `closest`: the item nearest to the point X,Y. Items within HALO count as at the point. With START, the search goes on from below that item.
            - `enclosed`: the items fully inside the rectangle.
            - `overlapping`: the items that touch the rectangle.
            - `withtag`: the items of TAGORID.
        }
        returns {A list of item IDs.}
        see {{canvas addtag}}
        example {
            canvas .fi
            .fi create rectangle 10 10 50 30 -tags box
            .fi create oval 60 10 90 40 -tags {round box}
            .fi find withtag {box && !round}
        } 1
        example {
            canvas .fi2
            .fi2 create rectangle 10 10 50 30
            .fi2 create rectangle 100 100 120 120
            .fi2 find overlapping 0 0 20 20
        } 1
        error {canvas .fi3; .fi3 find bogus} {bad search command "bogus": must be above, all, below, closest, enclosed, overlapping, or withtag} {TCL LOOKUP INDEX {search command} bogus}
        error {canvas .fi4; .fi4 find closest 0} {wrong # args: should be ".fi4 find closest x y ?halo? ?start?"} {TCL WRONGARGS}
    }

    subcommand focus {
        synopsis {PATHNAME focus ?TAGORID?}
        summary {Gives or sets the item that gets the keys.}
        description {
            With TAGORID, gives the focus of the canvas to the first item of TAGORID that has text, and an empty TAGORID removes it. With no argument, gives the ID of the item with the focus, or an empty string. The canvas itself needs the focus of `focus` to get keys.
        }
        returns {An item ID or an empty string with no argument, else an empty string.}
        see {{canvas icursor} {canvas bind}}
        example {
            canvas .fo
            .fo create text 10 10 -text Name
            .fo focus 1
            .fo focus
        } 1
        example {
            canvas .fo2
            .fo2 create rectangle 0 0 10 10
            .fo2 focus 1
            .fo2 focus
        } {} -note {A rectangle has no text, so it cannot get the focus.}
        error {canvas .fo3; .fo3 focus a b} {wrong # args: should be ".fo3 focus ?tagOrId?"} {TCL WRONGARGS}
    }

    subcommand gettags {
        synopsis {PATHNAME gettags TAGORID}
        summary {Gives the tags of an item.}
        description {
            Gives the tags of the first item of TAGORID, in the order of their addition. An ID with no item gives an empty list.
        }
        returns {A list of tags.}
        see {{canvas addtag} {canvas dtag}}
        example {
            canvas .gt
            .gt create oval 0 0 10 10 -tags {round shape}
            .gt gettags 1
        } {round shape}
        error {canvas .gt2; .gt2 gettags} {wrong # args: should be ".gt2 gettags tagOrId"} {TCL WRONGARGS}
    }

    subcommand icursor {
        synopsis {PATHNAME icursor TAGORID INDEX}
        summary {Moves the insertion cursor of a text item.}
        description {
            Puts the insertion cursor of each text item of TAGORID before the character at INDEX. The cursor shows while the item has the focus.
        }
        returns {An empty string.}
        see {{canvas index} {canvas focus}}
        example {
            canvas .ic
            .ic create text 0 0 -text hello
            .ic icursor 1 end
            .ic index 1 insert
        } 5
        error {canvas .ic2; .ic2 create text 0 0 -text abc; .ic2 icursor 1 bogus} {bad index "bogus"} {TK CANVAS ITEM_INDEX TEXT}
        error {canvas .ic3; .ic3 icursor} {wrong # args: should be ".ic3 icursor tagOrId index"} {TCL WRONGARGS}
    }

    subcommand image {
        since 1.0.0-beta.10
        synopsis {PATHNAME image IMAGENAME ?SUBSAMPLE? ?ZOOM? ?-box BOX? ?-zoom SCALE?}
        summary {Draws the canvas into a photo image.}
        description {
            Draws the items into the photo IMAGENAME, as in Tk 9. With a `-scrollregion`, the photo covers that region, both ends counted; else it covers the widget from 0,0. The background of the canvas fills the rest. A SUBSAMPLE keeps each Nth pixel, and a ZOOM repeats each pixel N times. The canvas draws at one pixel for each point, with no scale of the screen.

            Two options of ztk follow the words of Tk:

            - `-box {X0 Y0 X1 Y1}` draws that area of the canvas in place of the scroll region or the widget. The photo is X1 - X0 by Y1 - Y0 pixels.
            - `-zoom SCALE` draws the items at SCALE, from 0.01 to 64, so the shapes and the text stay sharp. A ZOOM word only repeats pixels.

            The photo is at most 8192 pixels on each side.

            When no photo has the name IMAGENAME, Tk 9.1 fails with an empty message and the error code `NONE`, and ztk does the same at the level 9.1. At the level 8.6, where `image` is an addition of ztk, the message is `image "NAME" doesn't exist` with the code `TK LOOKUP IMAGE NAME`.
        }
        returns {An empty string.}
        see {{image create}}
        example {
            canvas .ci -background #c0c0c0 -scrollregion {0 0 9 9}
            .ci create rectangle 0 0 0 9 -fill #000080 -outline #000080
            image create photo ci_shot
            .ci image ci_shot
            list [image width ci_shot] [image height ci_shot] [ci_shot get 0 0] [ci_shot get 5 5]
        } {10 10 {0 0 128} {192 192 192}}
        example {
            canvas .ci2 -background #c0c0c0 -scrollregion {0 0 9 9}
            image create photo ci_small
            .ci2 image ci_small 2
            list [image width ci_small] [image height ci_small]
        } {5 5} -note {A subsample of 2 halves each side.}
        example {
            canvas .ci4
            .ci4 create rectangle 10 10 20 20 -fill red -outline ""
            image create photo ci_box
            .ci4 image ci_box -box {10 10 30 20} -zoom 2
            list [image width ci_box] [image height ci_box] [ci_box get 5 5]
        } {40 20 {255 0 0}}
        error {canvas .ci3; .ci3 image} {wrong # args: should be ".ci3 image imagename ?subsample? ?zoom?"} {TCL WRONGARGS}
        error {canvas .ci6; .ci6 image no_such_photo} {} {NONE} -tcl 9.1
        error {canvas .ci5; image create photo ci_e; .ci5 image ci_e -zoom 0} {bad zoom "0": must be from 0.01 to 64} {NONE}
        option -box {
            type {list}
            summary {Draws that area of the canvas in place of the scroll region or the widget.}
        }
        option -zoom {
            type {number}
            summary {Draws the items at that scale.}
        }
    }

    subcommand path {
        since 1.0.0-beta.12
        synopsis {PATHNAME path data TAGORID ?-canvas?}
        synopsis {PATHNAME path flatten TAGORID ?TOLERANCE?}
        synopsis {PATHNAME path reverse TAGORID}
        synopsis {PATHNAME path point TAGORID FRACTION ?-canvas?}
        synopsis {PATHNAME path outline TAGORID}
        synopsis {PATHNAME path fromtext TAGORID}
        synopsis {PATHNAME path unite|subtract|intersect|exclude TAGORID ?-keep? ?OPTION VALUE ...?}
        summary {Gives the path data of an item, a point along it, a new path of its outline or of its text, or a new path of the regions of several items.}
        description {
            Works on the path data of a `path` item, and on the outline of a `line`, `polygon`, `rectangle`, `oval`, or `arc` item as path data.

            - `data` gives the path data of the first item of TAGORID, with absolute commands. An oval gives two arcs, and an `S` or `T` command gives a `C` or `Q`. With `-canvas` and a `-transform`, it gives the data in canvas space, with lines only.
            - `flatten` gives the path data with lines only: each curve becomes lines within TOLERANCE of it (0.25 by default).
            - `reverse` turns each path, line, and polygon of TAGORID the other way. A path keeps its curves.
            - `point` gives the point and the direction, in degrees from the x axis, at the FRACTION of the length of the first item: 0 is its start and 1 its end. With `-canvas`, the point is in canvas space.
            - `outline` makes a new path item for each item of TAGORID with a stroke: the shape of the stroke, filled with its color, and gives the new IDs. The dashes of the stroke are not in it.
            - `fromtext` makes a new path item for each text item of TAGORID: the outlines of its glyphs in canvas space, at the places of the paint, turned by `-angle` and by `-transform`, or along the path of `-along`, filled with the `-fill` of the text. It gives the new IDs. The text item stays. A text with no fill, and a glyph of a font of the system, which has no outline, give no path.
            - `unite`, `subtract`, `intersect`, and `exclude` make one new path item from the regions of the items of TAGORID, give its ID, and delete the items. `unite` has the points in any item, `subtract` the points of the bottom item that are in no other item, `intersect` the points in each item, and `exclude` the points in an odd count of items. With `-keep`, the items stay. Here TAGORID can also be a list of IDs and tags, such as `[list $a $b]`.

            The regions of a boolean operation follow the `-fillrule` and the `-transform` of each item. An open path, a line, and an arc have the region that a line from the end to the start closes. The width of an outline is not in the region: use `outline` first. The curves stay curves. The new item is at the top of the display order. It has the options of the bottom item that a path has, with its `-tags` and its `-transform`, and then each OPTION but `-d`. From a line at the bottom, it has the `-fill` and no outline. A bottom item with a `-transform` that has no inverse gives an error. When the result has no area, there is no new item and the command gives an empty string. A text, an image, a bitmap, a window, and an item with one point stay out of the operation and are not deleted.

            A crossing of two curves is exact to the last digits. Two curves that nearly touch count as crossing or not within 0.002% of the size of the drawing, and less for small curves. A long sliver thinner than that between them is not in the result. Points closer than a ten-millionth of the size of the drawing count as one point: a part of an item smaller than that is not in the result, and a whole item that small gives an error. The work counts for the compute limit (`ztk::limit -compute`). An error changes no item.

            A text, an image, a bitmap, or a window item has no path data: `data`, `flatten`, and `point` give an empty string.
        }
        returns {Path data, a list of x, y, and a direction, a list of IDs, or an empty string.}
        see {{canvas create} {canvas transform}}
        example {
            canvas .pd
            .pd create rectangle 0 0 10 5
            .pd path data 1
        } {M 0 0 L 10 0 L 10 5 L 0 5 Z}
        example {
            canvas .pd2
            .pd2 create path {M 0 0 h 20 v 20}
            list [.pd2 path point 1 0.25] [.pd2 path point 1 0.75]
        } {{10.0 0.0 0.0} {20.0 10.0 90.0}}
        example {
            canvas .pd5
            .pd5 create text 10 10 -text Hi -anchor nw -fill blue
            set id [.pd5 path fromtext 1]
            list [.pd5 type $id] [.pd5 itemcget $id -fill]
        } {path blue}
        example {
            canvas .pd6
            .pd6 create rectangle 0 0 10 10 -fill red
            .pd6 create rectangle 5 5 15 15 -fill blue
            set id [.pd6 path subtract all -keep -outline {}]
            list [.pd6 path data $id] [.pd6 itemcget $id -fill]
        } {{M 0 0 L 10 0 L 10 5 L 5 5 L 5 10 L 0 10 Z} red}
        example {
            canvas .pd7
            .pd7 create oval 0 0 20 20
            .pd7 create rectangle 0 10 20 20
            .pd7 path data [.pd7 path intersect all]
        } {M 20 10 A 10 10 0 0 1 0 10 Z}
        error {canvas .pd3; .pd3 create path {L 1 1}} {bad path data "L 1 1"} {NONE}
        error {canvas .pd4; .pd4 path spin 1} {bad path command "spin": must be data, exclude, flatten, fromtext, intersect, outline, point, reverse, subtract, or unite} {NONE}
        option -canvas {
            type {flag}
            summary {Gives the data in canvas space.}
        }
        option -keep {
            since 1.0.0-beta.28
            type {flag}
            summary {Keeps the items of a boolean operation.}
        }
    }

    subcommand paint {
        since 1.0.0-beta.12
        synopsis {PATHNAME paint create NAME ?OPTION VALUE ...?}
        synopsis {PATHNAME paint configure NAME ?OPTION? ?VALUE OPTION VALUE ...?}
        synopsis {PATHNAME paint cget NAME OPTION}
        synopsis {PATHNAME paint names}
        synopsis {PATHNAME paint delete ?NAME ...?}
        summary {Makes and changes the named paints of the canvas: gradients and patterns.}
        description {
            A paint fills or strokes an item through the item options `-fills` and `-strokes`. Each of them is a list of layers from the bottom, and each layer is a dictionary. A fill layer has `paint`, a color or the name of a paint; `opacity`; and `blend`. A stroke layer also has `width`, `cap`, `join`, `miterlimit`, `dash`, `dashoffset`, and `align`. A layer with no `paint`, or with a paint that was deleted, uses the color of the item. A stroke layer with no `width`, `cap`, `join`, `miterlimit`, or `dash` uses the one of the item.

            The options of a paint:

            - `-type`: `linear` (the default), `radial`, `conic`, or `pattern`.
            - `-from` and `-to`: the ends of a linear gradient.
            - `-center`, `-radius`, and `-focus`: the circle of a radial gradient and its focus point. `-center` and `-angle` (degrees from the x axis) for a conic gradient.
            - `-stops`: a list of offset and color pairs, offsets from 0 to 1.
            - `-units`: `item` (the default), where 0 0 is the top left corner of the box of the item and 1 1 its bottom right corner, or `canvas` for canvas points.
            - `-spread`: `pad` (the default), `repeat`, or `reflect`, for the space past the ends of a gradient.
            - `-transform`: a matrix of six numbers for the space of the paint.
            - `-image` and `-size`: the photo of a pattern, and the size of one tile in the space of the paint.

            The `blend` of a layer and the `align` of a stroke are stored, and each layer draws as `normal` and `center` for now.
        }
        returns {The NAME for `create`, the names for `names`, the option values for `cget` and `configure`, or an empty string.}
        see {{canvas create} {canvas itemconfigure}}
        example {
            canvas .pt
            .pt paint create sky -type linear -from {0 0} -to {0 1} -stops {0 #80c0ff 1 white}
            .pt create rectangle 0 0 200 100 -outline {} -fills {{paint sky}}
            .pt paint cget sky -stops
        } {0 #80c0ff 1 white}
        error {canvas .pt2; .pt2 paint cget none -type} {paint "none" does not exist} {NONE}
        error {canvas .pt3; .pt3 paint create g -type spiral} {bad value "spiral" for -type: must be linear, radial, conic, or pattern} {NONE}
    }

    subcommand svg {
        synopsis {PATHNAME svg ?-artboard NAME? ?-x X? ?-y Y? ?-width W? ?-height H?}
        synopsis {PATHNAME svg import DATA ?-tags TAGS?}
        summary {Gives the items as an SVG document of vectors, or reads an SVG document into items.}
        description {
            Gives an SVG document of the items in the area that starts at X Y, W by H canvas units. The area is the box of the artboard NAME with `-artboard` (see `artboard`), else the scroll region, or the box of all items when the canvas has no scroll region; `-x`, `-y`, `-width`, and `-height` replace a part of it. The artboards draw under the items. The canvas puts its items into a picture of `ztk::draw`, and the writer of `ztk::draw svg` writes it.

            A shape is a path with its fill and its outline: the width, the dashes, the caps, the joins, and the arrows of a line. A text is one `<text>` for each line, with its font and `-angle`. With `-along` each line, or each span of a line, is a `<textPath>`, or a `<text>` for each glyph with `-alongalign none` and for a line longer than its closed path. An image is its photo as PNG. A picture item is its picture. The `-transform` of an item is a group. An item with `-clip` is in a group with a `clipPath` of the path of its clip, without the outline of the clip, and the clip is left out. Each layer of `-fills` and `-strokes` is a path of its own. A linear or radial paint of `canvas paint` is a `linearGradient` or a `radialGradient`; a conic paint and a pattern use a color. A path keeps its `-fillrule`. A hidden item, a window item, and a bitmap item are left out. An item with the default color is black, as `itemcget` gives it, and not the color of the theme.

            `svg import` reads the SVG document DATA and makes a `path` item for each shape, a `text` item for each text, and an `image` item for each image, from the bottom to the top, with the tags TAGS, and gives the new IDs. A unit of the document is a canvas unit. The shapes keep their curves: `path`, `rect` with its corners, `circle`, `ellipse`, `line`, `polyline`, and `polygon`. Each item gets the fill, the stroke, the width, the caps, the joins, the miter limit, the fill rule, and the opacities of its shape. The transforms of the shape, of its groups, and of the `viewBox` of the root become its `-transform`. A `text` gives the characters of its body and of its `tspan` elements, with the white space collapsed, its font family, size, weight, and style, its fill, and its `text-anchor`; its `y` is the baseline. An `image` gives a new photo, scaled to the box of the element: of a `data:` URI in base64, or of a file through `image create photo -file`, with its errors and the root of the file commands; a relative path starts at the current folder. With no file capability, an image of a file is left out. A fill or a stroke of `url(#id)` that names a `linearGradient` or a `radialGradient` gives a new paint of `canvas paint` with the first free name `svgN`: the ends or the circle and the focus, the stops (or the stops of the gradient of its `href`), the units, `spreadMethod`, and `gradientTransform`, as a layer of `-fills` or `-strokes`. The opacity of a stop is left out. A `use` gives the items of the element of its `href`, or of the children of a `symbol`, with its style, its transform, and a move by its `x` and `y`. The items of a layer of Inkscape (a `g` with `inkscape:groupmode="layer"`) go to the canvas layer of its `inkscape:label`, made at the top when the canvas has none of that name, and the current layer stays. Clips and masks are left out, and a paint of another kind is no paint.
        }
        returns {The SVG document.}
        see {{canvas postscript} {canvas transform}}
        example {
            canvas .sv
            .sv create rectangle 10 10 30 20 -fill red -outline ""
            string match {*<path d="M10 10 L30 10 L30 20 L10 20 Z" fill="#ff0000"*} [.sv svg]
        } {1}
        example {
            canvas .si
            set ids [.si svg import {<svg width="40" height="20"><circle cx="10" cy="10" r="5" fill="red"/><rect x="20" y="5" width="10" height="10" fill="none" stroke="blue"/></svg>}]
            list $ids [.si itemcget 1 -fill] [.si itemcget 2 -outline] [.si bbox 1]
        } {{1 2} #ff0000 #0000ff {4 4 16 16}}
        error {canvas .sv2; .sv2 svg} {the area is empty} {NONE}
        error {canvas .sv4; .sv4 svg import {<p>no</p>}} {the data is not an SVG document} {NONE}
        error {canvas .sv3; .sv3 svg -dpi 2} {bad option "-dpi": must be -artboard, -height, -width, -x, or -y} {TCL LOOKUP INDEX option -dpi}
        option -artboard {
            since 1.0.0-beta.28
            type {name}
            value NAME
            summary {Takes the box of the artboard NAME as the area, as the export of a page.}
        }
        option -x {
            type {number}
            summary {Sets the left edge of the area in canvas units.}
        }
        option -y {
            type {number}
            summary {Sets the top edge of the area in canvas units.}
        }
        option -width {
            type {number}
            summary {Sets the width of the area in canvas units.}
        }
        option -height {
            type {number}
            summary {Sets the height of the area in canvas units.}
        }
        option -tags {
            type {list}
            summary {Sets the tags of the new items.}
        }
    }

    subcommand transform {
        since 1.0.0-beta.12
        synopsis {PATHNAME transform TAGORID ?MATRIX?}
        synopsis {PATHNAME transform TAGORID translate|rotate|scale|skew ARG ...}
        synopsis {PATHNAME transform TAGORID canvas|map|unmap ?X Y ...?}
        summary {Gives or changes the transform of items: a move, a turn, a scale, or a skew of the item as a whole.}
        description {
            Each item but a window item has the option `-transform`, a matrix of six numbers `{a b c d e f}` in the order of SVG: the point (x, y) of the item goes to (a*x + c*y + e, b*x + d*y + f) of the canvas. The empty value is no transform. The coordinates of the item stay as `coords` gives and sets them, and `bbox`, `find`, the bindings, and the paint use the mapped item.

            With no other word, the command gives the matrix of the first item of TAGORID, `1 0 0 1 0 0` for no transform. A MATRIX sets it on each item, and an empty MATRIX takes it away.

            - `translate DX DY` moves each item by DX DY.
            - `rotate ANGLE ?X Y?` turns each item by ANGLE degrees around X Y (0 0 by default). A positive angle turns clockwise on the screen, as in SVG.
            - `scale SX ?SY? ?X Y?` scales each item around X Y.
            - `skew AX AY ?X Y?` skews each item by AX degrees along x and AY degrees along y.
            - `canvas` gives the full matrix from the item to the canvas.
            - `map X Y ?X Y ...?` maps points of the item to the canvas, and `unmap` maps points of the canvas to the item.

            Each change multiplies the new matrix before the old one. For an item with a transform, `move` changes the translation, and `scale` and `rotate` multiply into the matrix: the coordinates stay. A matrix with no inverse makes the item get no hit.
        }
        returns {The matrix, the mapped points, or an empty string.}
        see {{canvas move} {canvas scale}}
        example {
            canvas .tf
            .tf create rectangle 0 0 10 10 -fill red
            .tf transform 1 translate 100 50
            list [.tf transform 1] [.tf coords 1] [.tf find overlapping 104 54 106 56]
        } {{1 0 0 1 100 50} {0.0 0.0 10.0 10.0} 1}
        example {
            canvas .tf2
            .tf2 create line 0 0 10 0 -transform {0 1 -1 0 0 0}
            .tf2 transform 1 map 10 0
        } {0.0 10.0} -note {A turn by 90 degrees clockwise.}
        error {canvas .tf3; .tf3 create line 0 0 1 1; .tf3 transform 1 {1 2 3}} {bad transform "1 2 3": must be a list of 6 numbers} {NONE}
    }

    subcommand history {
        since 1.0.0-beta.17
        synopsis {PATHNAME history ?on ?-limit N?|off|clear?}
        synopsis {PATHNAME history mark ?LABEL?}
        synopsis {PATHNAME history undo|redo}
        synopsis {PATHNAME history steps}
        synopsis {PATHNAME history get STEP}
        synopsis {PATHNAME history quiet SCRIPT}
        summary {Records the changes of the items, and undoes and redoes them in steps.}
        description {
            With `history on`, the canvas records each change of its items: `create`, `delete`, `coords`, `move`, `moveto`, `scale`, `rotate`, `itemconfigure`, `addtag`, `dtag`, `raise`, `lower`, the text subcommands, the setters of `transform`, `path reverse`, `group`, `path fromtext`, `path outline`, `svg import`, and `bulk`. It also records each `layer` command that changes a layer or puts an item in one. `layer current` changes no layer, so it is no step. The record is off by default. A boolean word of Tcl, such as 1 or false, also turns it on or off. With no argument, the command gives 1 or 0.

            - `mark ?LABEL?` closes the open step: the changes after the last mark are one step.
            - `undo` puts the items of the last step back, and `redo` does the step again. Each gives 1, or 0 when there is no step to undo or redo. Changes after the last mark become a step first.
            - `steps` gives a list of two elements: the labels of the steps, and the count of the steps that are done. The steps after that count are the steps to redo. A new change after an undo drops them.
            - `get STEP` gives the records of the step STEP, from 0: `{create ID TYPE COORDS OPTIONS}`, `{delete ID TYPE COORDS OPTIONS}`, `{coords ID OLD NEW}`, `{config ID OPTION OLD NEW}`, `{order ID OLDBELOW NEWBELOW}`, where BELOW is the id of the item below, or 0 at the bottom, and `{layer ID OLD NEW}` with the names of the layers. An item that goes into another group, or a new item in a group, also has `{group ID OLDGROUP NEWGROUP}`, with 0 for no group. A step that changes the layers starts with `{layers OLD NEW}`: each is a list of the names and the options of the layers from the bottom.
            - `quiet SCRIPT` runs SCRIPT, and its changes of the items are no record and send no `<<CanvasChanged>>`, as the handles of `ztk::canvas` are. Use it for the marks of an editor: the outline of a shape that the user draws, or the guides of a snap. It gives the result of SCRIPT.
            - `on -limit N` keeps at most N steps (0 for no limit). `off` stops the record and drops the steps. `clear` drops the steps.

            An undo and a redo use the commands of the canvas, so `changes` and `<<CanvasChanged>>` see their changes. An item that an undo brings back keeps its id, its layer, and its place. A paint that `svg import` made stays after an undo. The coordinates of a path are its path data.
        }
        returns {1 or 0 for `undo`, `redo`, and no argument; a list for `steps` and `get`; else an empty result.}
        see {{canvas changes} {canvas bulk}}
        example {
            canvas .hi
            .hi history on
            .hi create rectangle 0 0 10 10 -fill red
            .hi history mark Draw
            .hi itemconfigure 1 -fill blue
            .hi history mark Color
            .hi history undo
            list [.hi itemcget 1 -fill] [.hi history steps]
        } {red {{Draw Color} 1}}
        example {
            canvas .hq
            .hq history on
            .hq history quiet {.hq create line 0 0 10 10 -tags preview}
            .hq create rectangle 0 0 10 10
            .hq history mark Draw
            list [.hq history steps] [llength [.hq find all]]
        } {{Draw 1} 2}
        example {
            canvas .hl
            .hl history on
            .hl create rectangle 0 0 10 10
            .hl history mark Draw
            .hl layer create Notes
            .hl layer set 1 Notes
            .hl history mark Move
            .hl history undo
            list [.hl layer names] [.hl layer of 1] [.hl history steps]
        } {default default {{Draw Move} 1}}
        error {canvas .hi2; .hi2 history get 0} {bad step "0": must be from 0 to the count of steps less 1} {NONE}
        error {canvas .hi3; .hi3 history spin} {bad option "spin": must be clear, get, mark, off, on, quiet, redo, steps, or undo} {TCL LOOKUP INDEX option spin}
        option -limit {
            type {integer}
            summary {Keeps at most that many steps, and 0 keeps all of them.}
        }
    }


    subcommand changes {
        since 1.0.0-beta.17
        synopsis {PATHNAME changes ?on|off|get?}
        summary {Records the changes of the items, and sends `<<CanvasChanged>>`.}
        description {
            With `changes on`, each subcommand that changes items records `{ID KIND}` for each item that it changes. The canvas then sends the virtual event `<<CanvasChanged>>` one time, when the event loop is idle after one or more changes. `changes get` gives the list of records and empties it. `changes off` stops the records and empties the list. With no other word, `changes` gives 1 when it is on, else 0. It is off by default. A boolean word of Tcl, such as 1 or false, does the same as `on` or `off`.

            The kinds:

            - `create` and `delete`.
            - `coords`: the points or the transform changed, by `coords`, `move`, `moveto`, `scale`, `rotate`, `transform`, or `path reverse`.
            - `config`: `itemconfigure` with a value, `addtag`, `dtag`, or a change of the text of a text item. A `move` or `moveto` of a text on its `-along` path gives this kind too, because it changes `-alongoffset`. A text that moves together with its base line changes no value and gives no record.
            - `order`: `raise` or `lower`.
            - `layer`: `layer set`, or `layer delete` with `-into`.
            - `group`: the group of the item changed, or its place in the group, by `group add`, `group remove`, `group ungroup`, or a `layer set` of an item in a group. A `raise` or a `lower` that puts an item into another group gives `order` and `group`.

            A delete of a group gives a record for each item under it.

            The handles and the selection of `ztk::canvas` are not recorded.
        }
        returns {1 or 0, the list of records, or an empty string.}
        example {
            canvas .ch
            .ch changes on
            .ch create oval 0 0 10 10
            .ch move 1 5 5
            .ch changes get
        } {{1 create} {1 coords}}
        example {
            canvas .ch4
            .ch4 changes true
            set on [.ch4 changes]
            .ch4 changes 0
            list $on [.ch4 changes]
        } {1 0}
        error {canvas .ch2; .ch2 changes now} {bad option "now": must be get, off, or on} {TCL LOOKUP INDEX option now}
        error {canvas .ch3; .ch3 changes on off} {wrong # args: should be ".ch3 changes ?on|off|get?"} {TCL WRONGARGS}
    }
    subcommand imove {
        synopsis {PATHNAME imove TAGORID INDEX X Y}
        summary {Moves one point of a line, a polygon, or a path.}
        description {
            Moves one point of each item of TAGORID to X,Y. INDEX counts the coordinates, as in `index`, and the point that holds the coordinate at INDEX moves. The other points stay.
        }
        returns {An empty string.}
        see {{canvas coords} {canvas move}}
        example {
            canvas .im
            .im create line 0 0 10 10 20 0
            .im imove 1 2 7 7
            .im coords 1
        } {0.0 0.0 7.0 7.0 20.0 0.0}
        error {canvas .im2; .im2 imove} {wrong # args: should be ".im2 imove tagOrId index x y"} {TCL WRONGARGS}
    }

    subcommand index {
        synopsis {PATHNAME index TAGORID INDEX}
        summary {Gives the number of a place in a text item, or of a coordinate of a line, a polygon, or a path.}
        description {
            For a text item, INDEX is a number, `end`, `insert`, `sel.first`, `sel.last`, or `@X,Y`. For a line, a polygon, or a `path`, the index counts the coordinates, and `end` is the count of the coordinates.
        }
        returns {An integer.}
        see {{canvas icursor} {canvas dchars}}
        example {
            canvas .ix
            .ix create text 0 0 -text abc
            .ix index 1 end
        } 3
        error {canvas .ix2; .ix2 index 1 end} {can't find an indexable item "1"} {TK CANVAS INDEXABLE_ITEM}
        error {canvas .ix3; .ix3 create text 0 0 -text abc; .ix3 index 1 bogus} {bad index "bogus"} {TK CANVAS ITEM_INDEX TEXT}
    }

    subcommand insert {
        synopsis {PATHNAME insert TAGORID INDEX TEXT}
        summary {Inserts text into a text item, or points into a line, a polygon, or a path.}
        description {
            For a text item, puts TEXT before the character at INDEX. For a line or a polygon, TEXT is a list of coordinates, and the coordinates go before the coordinate at INDEX.

            For a `path`, each new point is the end of a line. The lines go before the segment that has the point at INDEX, so a point in the middle of a curve puts them before the curve. At the start of a subpath, the first new point is the new start. At `end`, the lines go before the last close of the path.
        }
        returns {An empty string.}
        see {{canvas dchars} {canvas rchars}}
        example {
            canvas .in
            .in create text 0 0 -text world
            .in insert 1 0 "hello "
            .in itemcget 1 -text
        } {hello world}
        example {
            canvas .in2
            .in2 create line 0 0 10 10
            .in2 insert 1 end {20 0}
            .in2 coords 1
        } {0.0 0.0 10.0 10.0 20.0 0.0}
        error {canvas .in3; .in3 insert} {wrong # args: should be ".in3 insert tagOrId beforeThis string"} {TCL WRONGARGS}
    }

    subcommand itemcget {
        synopsis {PATHNAME itemcget TAGORID OPTION}
        summary {Gives the value of an option of an item.}
        description {
            Gives the value of OPTION of the first item of TAGORID. An ID with no item gives an empty string.
        }
        returns {The value of the option.}
        see {{canvas itemconfigure}}
        example {
            canvas .ig
            .ig create rectangle 0 0 10 10 -fill red
            .ig itemcget 1 -fill
        } red
        error {canvas .ig2; .ig2 itemcget} {wrong # args: should be ".ig2 itemcget tagOrId option"} {TCL WRONGARGS}
    }

    subcommand itemconfigure {
        synopsis {PATHNAME itemconfigure TAGORID ?OPTION? ?VALUE? ?OPTION VALUE ...?}
        summary {Gives or sets the options of the items.}
        description {
            With no OPTION, gives a list with an entry for each option of the first item of TAGORID. With one OPTION, gives its entry: the option, two empty strings, the default, and the value. With pairs of options and values, sets the options of each item of TAGORID. The `create` command lists the options of each type.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{canvas itemcget} {canvas create}}
        example {
            canvas .ifc
            .ifc create rectangle 0 0 10 10 -tags box
            .ifc create oval 0 0 10 10 -tags box
            .ifc itemconfigure box -fill blue
            .ifc itemcget 2 -fill
        } blue
        example {
            canvas .ifc2
            .ifc2 create rectangle 0 0 10 10
            llength [.ifc2 itemconfigure 1]
        } 23
        error {canvas .ifc3; .ifc3 create rectangle 0 0 1 1; .ifc3 itemconfigure 1 -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    }

    subcommand lower {
        synopsis {PATHNAME lower TAGORID ?BELOW?}
        summary {Moves items lower in the order of the display.}
        description {
            Moves the items of TAGORID below the lowest item of BELOW, or below each other item with no BELOW. The items keep their order among themselves.

            For an item in a group, `lower` with no BELOW stays in the group, and a group moves with each item under it. See `group` for the rules with a BELOW.
        }
        returns {An empty string.}
        see {{canvas raise}}
        example {
            canvas .lo
            .lo create rectangle 0 0 10 10
            .lo create oval 0 0 10 10
            .lo lower 2
            .lo find all
        } {2 1}
        error {canvas .lo2; .lo2 create oval 0 0 1 1; .lo2 lower 1 99} {tagOrId "99" doesn't match any items} {TK CANVAS ITEM} -tcl 8.6
        example {
            canvas .lo9
            .lo9 create oval 0 0 1 1
            .lo9 lower 1 99
        } {} -tcl 9.1
        error {canvas .lo3; .lo3 lower} {wrong # args: should be ".lo3 lower tagOrId ?belowThis?"} {TCL WRONGARGS}
    }

    subcommand move {
        synopsis {PATHNAME move TAGORID DX DY}
        summary {Moves the items by a distance.}
        description {
            Adds DX to each x coordinate and DY to each y coordinate of each item of TAGORID. A text with `-along` slides on its path: its `-alongoffset` changes by the part of DX DY along the path, and its coordinates stay. When its base line is in TAGORID too, the text moves with it and keeps its offset.
        }
        returns {An empty string.}
        see {{canvas moveto} {canvas coords}}
        example {
            canvas .mv
            .mv create rectangle 0 0 10 10
            .mv move 1 5 5
            .mv coords 1
        } {5.0 5.0 15.0 15.0}
        error {canvas .mv2; .mv2 move 1 x 0} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {canvas .mv2; .mv2 move 1 x 0} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
        error {canvas .mv3; .mv3 move} {wrong # args: should be ".mv3 move tagOrId xAmount yAmount"} {TCL WRONGARGS}
    }

    subcommand moveto {
        synopsis {PATHNAME moveto TAGORID X Y}
        summary {Moves the items so that their box starts at a point.}
        description {
            Moves the items of TAGORID so that the top left corner of the box of their first item, as `bbox` gives it, is at X,Y. An empty X or Y keeps that coordinate.
        }
        returns {An empty string.}
        see {{canvas move} {canvas bbox}}
        example {
            canvas .mt
            .mt create rectangle 0 0 10 10
            .mt moveto 1 50 50
            .mt bbox 1
        } {50 50 62 62}
        error {canvas .mt2; .mt2 moveto} {wrong # args: should be ".mt2 moveto tagOrId x y"} {TCL WRONGARGS}
    }

    subcommand pdf {
        since 1.0.0-beta.17
        synopsis {PATHNAME pdf ?-artboard NAME? ?-file FILE? ?-x X? ?-y Y? ?-width W? ?-height H?}
        summary {Gives the items as a PDF file of one page of vectors.}
        description {
            Gives a PDF file of one page with the items in the area that starts at X Y, W by H canvas units. The area is the box of the artboard NAME with `-artboard` (see `artboard`), else the scroll region, or the box of all items when the canvas has no scroll region; `-x`, `-y`, `-width`, and `-height` replace a part of it. The artboards draw under the items. A canvas unit is 0.75 point on the page, as in `postscript`. The canvas puts its items into a picture of `ztk::draw`, and the writer of `ztk::draw pdf` writes it.

            The shapes are vectors with their fills and outlines, and with each layer of `-fills` and `-strokes`. A fill with a linear or radial paint of `canvas paint` is a shading of the PDF; a conic paint, a pattern, and a stroke with a paint use a color. A path keeps its `-fillrule`. A text is text with an embedded subset of its TrueType font, so a reader can copy and search it. A text in a variable font, such as the built-in font, uses the default instance of the font. An image is its photo. A hidden item, a window item, and a bitmap item are left out.

            With `-file`, the command writes the file FILE through `open`, so the rules of the interpreter for files apply, and gives an empty result.
        }
        returns {The bytes of the PDF file, or an empty result with `-file`.}
        see {{canvas svg} {canvas postscript} {ztk::draw pdf}}
        example {
            canvas .pf
            .pf create rectangle 10 10 30 20 -fill red
            string range [.pf pdf] 0 4
        } {%PDF-}
        error {canvas .pf2; .pf2 pdf} {the area is empty} {NONE}
        error {canvas .pf3; .pf3 pdf -dpi 2} {bad option "-dpi": must be -artboard, -file, -height, -width, -x, or -y} {TCL LOOKUP INDEX option -dpi}
        option -file {
            type {string}
            summary {Writes the PDF to this file.}
        }
        option -artboard {
            since 1.0.0-beta.28
            type {name}
            value NAME
            summary {Takes the box of the artboard NAME as the area, as the export of a page.}
        }
        option -x {
            type {number}
            summary {Sets the left edge of the area in canvas units.}
        }
        option -y {
            type {number}
            summary {Sets the top edge of the area in canvas units.}
        }
        option -width {
            type {number}
            summary {Sets the width of the area in canvas units.}
        }
        option -height {
            type {number}
            summary {Sets the height of the area in canvas units.}
        }
    }

    subcommand pick {
        since 1.0.0-beta.17
        synopsis {PATHNAME pick X Y ?-halo PX? ?-group? ?-all? ?-hidden? ?-locked?}
        summary {Gives the items at a point of the canvas, by their true shape.}
        description {
            Gives the top item whose shape is at most the halo from the canvas point X Y. The test is the one of the bindings: the point goes through the inverse of the `-transform` of each item. A filled shape is hit inside it, and a shape with no fill only near its outline. The halo PX is in window pixels, so it is the same at each zoom. The default is the `-closeenough` of the canvas.

            - `-group` gives the top group that holds the item, in place of the item. An item in no group stays. With `-all`, each group is in the list one time for the items that are next to each other in the result.
            - `-all` gives each item at the point, from the top down.
            - `-hidden` also tests the hidden items.
            - `-locked` also tests the disabled items, which the bindings skip.

            A window item is never a result. The result is empty when no item is at the point.
        }
        returns {The id of the top item, or a list of ids with `-all`.}
        see {{canvas find} {canvas transform}}
        example {
            canvas .pk
            .pk create rectangle 10 10 50 50 -fill red
            .pk create oval 30 30 70 70
            list [.pk pick 40 40] [.pk pick 50 30 -all] [.pk pick 60 60]
        } {1 {2 1} {}}
        error {canvas .pk2; .pk2 pick 1 2 -under} {bad option "-under": must be -all, -group, -halo, -hidden, or -locked} {TCL LOOKUP INDEX option -under}
        option -halo {
            type {integer}
            summary {Sets the distance from the point in window pixels.}
        }
        option -group {
            since 1.0.0-beta.31
            type {flag}
            summary {Gives the top group that holds the item, in place of the item.}
        }
        option -all {
            type {flag}
            summary {Gives each item at the point, from the top down.}
        }
        option -hidden {
            type {flag}
            summary {Tests the hidden items too.}
        }
        option -locked {
            type {flag}
            summary {Tests the disabled items too.}
        }
    }

    subcommand snap {
        since 1.0.0-beta.17
        synopsis {PATHNAME snap X Y ?-radius PX? ?-targets LIST? ?-exclude TAGORID? ?-tags TAGORID? ?-visible BOOLEAN? ?-unlocked BOOLEAN? ?-box {X0 Y0 X1 Y1}? ?-smart LIST? ?-from {X Y}? ?-angles LIST? ?-all?}
        summary {Gives the best snap of a canvas point to the items near it.}
        description {
            Looks for targets within `-radius` window pixels of the canvas point X Y (default 8, at each zoom). The targets are the kinds of `-targets` (default each one):

            - `point`: the end points of the commands of a shape. `midpoint`: the middle of each segment.
            - `corner`, `edgecenter`, `center`: the corners, the middles of the edges, and the center of the box of an item.
            - `crossing`: the crossings of the outlines of two items. `nearest`: the nearest point of an outline.
            - `baseline`: the nearest point of the base line of a line of a text.
            - `grid`: with the canvas option `-grid`, the nearest point of the grid, at any distance. It has an empty `item`.
            - `guide`: the nearest guide of `guide`, or two guides that are each within the radius.
            - `artboard`: the corners, the middles of the edges, the center, and the edges of a visible artboard.

            The best target is the nearest point of an item or of an artboard. With none, it is a guide or an edge of an artboard, then a smart guide, then the grid, then the nearest point of an outline (`nearest`). A vertical or horizontal guide or edge moves one axis. The nearest other guide or edge within the radius moves the other axis; with none, a smart guide, then the grid, moves it, but never past the end of an edge. The result is a dictionary with `x`, `y`, `item`, `kind`, `distance`, and `guides`, or an empty string with no target. For a guide or an artboard, `item` is empty and the dictionary also has `name`. For an edge of an artboard, `guides` has the line of the edge through the point or the box. A guide is a line of its own, so it adds no line to `guides`. Shapes use their `-transform`.

            `-exclude` takes items away, and `-tags` keeps only the items that match. Hidden items and disabled items are no target, unless `-visible 0` or `-unlocked 0`. `-visible 0` also takes the hidden artboards and the guides of a hidden layer. `-exclude` and `-tags` do not change the guides, the artboards, and the grid; `-targets` leaves them out. The handles of `ztk::canvas` are never a target. With `-box`, the corners, the middles of the edges, and the center of a moving box look for the targets, and the result also has `dx` and `dy`, the move that snaps the box. `-all` gives each candidate in the order of the best, as a list of dictionaries.

            `-smart` turns on the smart guides, which line up the point or the box with the boxes of the items in the window, on each axis apart. Each axis takes the smallest move within the radius:

            - `edge`: the point, or an edge of the box, on an edge of an item. `center`: the point, or the center of the box, on the center of an item.
            - `gap`, with `-box`: the space between the box and the next item in its row equals a space between two items next to each other in the row, or the box goes in the middle between its two neighbors.
            - `size`, with `-from`: the distance from the point of `-from` equals the width or the height of an item, as for the corner of a new rectangle.
            - `angle`, with `-from`: the point goes on a line through the point of `-from` at one of the angles of `-angles`, in degrees counterclockwise (default `{0 45 90}`). An angle wins when it is no farther than the move of an axis.

            With `artboard` in `-targets`, `edge` and `center` line up with the visible artboards too.

            A target of the kinds of `-targets` other than `nearest` and `grid` wins over a smart guide, and a smart guide wins over `nearest`. The result of a smart guide has the kind of the smaller move, its item (empty for an angle and for an artboard), and in `guides` the lines to draw for the feedback, each as `x0 y0 x1 y1` in canvas units: the line of an edge or a center through the item and the point, the two equal spaces of a gap, the two sizes, or the line of an angle.
        }
        returns {A dictionary, a list of dictionaries with `-all`, or an empty string.}
        see {{canvas pick} {canvas guide} {canvas artboard} {ztk::canvas}}
        example {
            canvas .sn
            .sn create rectangle 10 10 50 50
            .sn create line 0 30 100 30
            list [dict get [.sn snap 49 12] kind] [dict get [.sn snap 11 32 -targets crossing] y]
        } {corner 30.0}
        example {
            canvas .sg
            .sg create rectangle 10 10 110 60
            .sg create rectangle 200 10 260 60
            set s [.sg snap 0 0 -box {352 20 402 50} -smart gap]
            list [dict get $s kind] [dict get $s dx] [dict get $s guides]
        } {gap -2.0 {{110.0 35.0 200.0 35.0} {260.0 35.0 350.0 35.0}}}
        example {
            canvas .sp
            .sp artboard create page -box {0 0 300 200}
            set s [.sp snap 297 77]
            list [dict get $s x] [dict get $s y] [dict get $s kind] [dict get $s name] [dict get $s guides]
        } {300.0 77.0 artboard page {{300.0 0.0 300.0 200.0}}}
        error {canvas .sn2; .sn2 snap 1 1 -targets foo} {bad target "foo": must be point, midpoint, nearest, crossing, center, corner, edgecenter, baseline, grid, guide, or artboard} NONE
        error {canvas .sn3; .sn3 snap 1 1 -size 2} {bad option "-size": must be -all, -angles, -box, -exclude, -from, -radius, -smart, -tags, -targets, -unlocked, or -visible} {TCL LOOKUP INDEX option -size}
        error {canvas .sn4; .sn4 snap 1 1 -smart corner} {bad smart guide "corner": must be edge, center, gap, size, or angle} NONE
        option -radius {
            type {integer}
            summary {Sets the distance to look for targets in window pixels.}
        }
        option -targets {
            type {list}
            summary {Sets the kinds of targets to look for.}
        }
        option -exclude {
            type {string}
            summary {Takes the items of this tag or id away from the targets.}
        }
        option -tags {
            type {string}
            summary {Keeps only the items that match this tag or id.}
        }
        option -visible {
            type {boolean}
            summary {Takes hidden items as targets when it is 0.}
        }
        option -unlocked {
            type {boolean}
            summary {Takes disabled items as targets when it is 0.}
        }
        option -box {
            type {list}
            summary {Looks for targets with the corners, the middles of the edges, and the center of this box.}
        }
        option -smart {
            type {list}
            summary {Turns on the smart guides of these kinds.}
        }
        option -from {
            type {list}
            summary {Sets the point that the guides `size` and `angle` start from.}
        }
        option -angles {
            type {list}
            summary {Sets the angles of the guide `angle` in degrees counterclockwise.}
        }
        option -all {
            type {flag}
            summary {Gives each candidate in the order of the best.}
        }
    }

    subcommand artboard {
        since 1.0.0-beta.28
        synopsis {PATHNAME artboard create NAME ?OPTION VALUE ...?}
        synopsis {PATHNAME artboard configure NAME ?OPTION? ?VALUE OPTION VALUE ...?}
        synopsis {PATHNAME artboard cget NAME OPTION}
        synopsis {PATHNAME artboard names}
        synopsis {PATHNAME artboard delete ?NAME ...?}
        synopsis {PATHNAME artboard at X Y}
        summary {Makes named boxes, such as the pages of a document, that draw under the items.}
        description {
            An artboard is a named box in canvas units, such as a page. It is no item: it has no id and no tags, and `find` never gives it. The artboards draw under the items, in the order of their creation, with their `-fill`.

            - `create` makes an artboard. `-box` gives its corners. `-size` gives a paper size: `A3`, `A4`, `A5`, `Letter`, `Legal`, or a list of a width and a height in canvas units. A canvas unit is a pixel of 96 to the inch, 0.75 point on a page of `pdf`, so A4 is 793.7 by 1122.5 units and Letter 816 by 1056, and the export of the artboard is a page of the paper size. The box of a size starts at `-origin`, by default `{0 0}`; `-orientation portrait` puts the short side across, and `landscape` the long side. With no `-orientation`, or an empty one, a paper stands upright and a list of a width and a height stays as given. A later `-box` replaces the size, and a later `-size`, `-origin`, or `-orientation` makes the box of the size again. A box needs a finite width and height above 0. An artboard with no `-box` and no `-size` has the box `0 0 0 0`: it draws nothing, `at` never gives it, and an export of it gives `the area is empty`.
            - `-fill` is the color of the box, white by default; an empty value draws nothing. `-visible 0` hides the artboard and keeps it from `at`. An item belongs to no artboard, so the screen never cuts the items at an artboard; `svg -artboard NAME` and `pdf -artboard NAME` export the box of the artboard, with the parts of the items in it.
            - `configure` gives the options as a list of pairs, gives one option, or sets options. `cget` gives one option; `-box` gives the box after a size.
            - `names` gives the artboards in the order of their creation. `delete` deletes each artboard of the names, and a name with no artboard is no error. `at` gives the name of the last visible artboard whose box holds the point, or an empty string.

            `history` and `changes` do not record the changes of the artboards, and `postscript` does not draw them. `image` draws them.
        }
        returns {The name for `create`; a list for `names` and `configure` with no option; a value for `cget`; a name or an empty string for `at`; else an empty result.}
        see {{canvas layer} {canvas pdf} {canvas svg}}
        example {
            canvas .ab
            .ab artboard create page -size A4 -orientation landscape -origin {10 10}
            .ab artboard cget page -box
        } {10 10 1132.51968503937 803.7007874015748}
        example {
            canvas .ab7
            .ab7 artboard create slide -size {800 600}
            .ab7 artboard cget slide -box
        } {0 0 800 600}
        example {
            canvas .ab2
            .ab2 artboard create a -box {0 0 100 100}
            .ab2 artboard create b -box {50 50 150 150}
            list [.ab2 artboard at 75 75] [.ab2 artboard at 10 10] [.ab2 artboard at 200 200]
        } {b a {}}
        error {canvas .ab3; .ab3 artboard create p -size B5} {bad size "B5": must be A3, A4, A5, Letter, Legal, or a list of a width and a height} {NONE}
        error {canvas .ab6; .ab6 artboard create p -box {5 5 5 9}} {the box of an artboard needs a finite width and height above 0} {NONE}
        error {canvas .ab4; .ab4 artboard cget p -box} {artboard "p" does not exist} {TK LOOKUP ARTBOARD p}
        error {canvas .ab5; .ab5 artboard create p -fill nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    subcommand guide {
        since 1.0.0-beta.28
        synopsis {PATHNAME guide create -x X}
        synopsis {PATHNAME guide create -y Y}
        synopsis {PATHNAME guide create -angle ANGLE -through {X Y}}
        synopsis {PATHNAME guide configure NAME ?OPTION? ?VALUE OPTION VALUE ...?}
        synopsis {PATHNAME guide cget NAME OPTION}
        synopsis {PATHNAME guide names}
        synopsis {PATHNAME guide delete ?NAME ...?}
        synopsis {PATHNAME guide layer ?LAYER?}
        summary {Makes guides, lines that points and boxes snap to.}
        description {
            A guide is a line with no end in canvas units. It is no item: it has no id and no tags, and `find` never gives it. `snap` and the drags of `ztk::canvas` with `-snap` take the guides as targets.

            - `create` makes a guide and gives its name, such as `guide1`. `-x` gives a vertical guide, `-y` a horizontal one, and `-angle` with `-through` a guide through a point at an angle in degrees counterclockwise. A canvas has at most 1,000 guides.
            - `configure` gives the options as a list of pairs, gives one option, or moves the guide. `-x`, `-y`, or `-angle` with `-through` can also change the kind of the guide. `cget` gives one option, which is empty when the kind of the guide does not have it.
            - `names` gives the guides in the order of their creation. `delete` deletes each guide of the names, and a name with no guide is no error.
            - `layer` names the layer that the guides draw in, which must have `-space screen`. With no word it gives the name, or an empty string, and with an empty word the guides stop drawing. The guides draw only with such a layer: as thin lines in the text color of the canvas at about a third of its strength, one pixel wide at each zoom, over the items of the canvas and under the items of the layer. While the layer is hidden, the guides are no target. A layer that is back at `-space canvas` does not draw the guides, and its `-visible` changes nothing for them. A locked layer changes nothing for them.

            `history` and `changes` do not record the guides, and `image`, `svg`, `pdf`, and `postscript` do not draw them.
        }
        returns {The name for `create`; a list for `names` and `configure` with no option; a value for `cget`; the name of the layer for `layer`; else an empty result.}
        see {{canvas snap} {canvas layer} {canvas artboard} {ztk::canvas}}
        example {
            canvas .gu
            .gu guide create -x 100
            .gu guide create -y 50
            set s [.gu snap 103 49]
            list [.gu guide names] [dict get $s x] [dict get $s y] [dict get $s kind] [dict get $s name]
        } {{guide1 guide2} 100.0 50.0 guide guide2}
        example {
            canvas .gu6 -grid 30
            .gu6 guide create -x 100
            .gu6 guide create -y 50
            set s [.gu6 snap 93 43]
            list [dict get $s x] [dict get $s y] [dict get $s guides]
        } {100.0 50.0 {}}
        example {
            canvas .gu2
            .gu2 layer create marks -space screen
            .gu2 guide layer marks
            .gu2 guide create -angle 45 -through {0 100}
            .gu2 guide configure guide1 -angle 30
            list [.gu2 guide configure guide1] [.gu2 guide layer]
        } {{{-angle 30.0} {-through {0.0 100.0}} {-x {}} {-y {}}} marks}
        error {canvas .gu3; .gu3 guide create -angle 45} {a guide needs one of -x, -y, or -angle with -through} {NONE}
        error {canvas .gu4; .gu4 guide cget g -x} {guide "g" does not exist} {TK LOOKUP GUIDE g}
        error {canvas .gu5; .gu5 guide layer default} {the layer "default" of the guides needs -space screen} {NONE}
        option -x {
            type {number}
            summary {Puts a vertical guide at this x in canvas units.}
        }
        option -y {
            type {number}
            summary {Puts a horizontal guide at this y in canvas units.}
        }
        option -angle {
            type {number}
            summary {Sets the angle of the guide in degrees counterclockwise.}
        }
        option -through {
            type {list}
            summary {Sets a point of the guide with an angle.}
        }
    }
    subcommand group {
        since 1.0.0-beta.31
        synopsis {PATHNAME group add GROUP TAGORID ?-above REF? ?-below REF?}
        synopsis {PATHNAME group remove TAGORID}
        synopsis {PATHNAME group ungroup GROUP}
        synopsis {PATHNAME group children GROUP}
        synopsis {PATHNAME group descendants GROUP}
        synopsis {PATHNAME group parent TAGORID}
        summary {Puts items into groups, and gives the tree of the groups.}
        description {
            A group is an item of the type `group`, which `create group` makes. It has an id, tags, and a state, and it can hold items and other groups. It has no coordinates and does not draw. GROUP is a TAGORID, and its first match that is a group counts.

            - `add` moves each item that matches TAGORID into GROUP, at the top or just above or below REF, an item under GROUP. The items keep their order among themselves.
            - `remove` moves each match one level up, just above its group. A match in no group stays as it is.
            - `ungroup` puts the items of GROUP into the group that holds it, at the same place of the display order, and deletes GROUP.
            - `children` gives the ids of the items directly in GROUP, in display order. `descendants` gives each item under GROUP.
            - `parent` gives the group of the first match, or an empty string for an item in no group.

            When a match of `add` or `remove` is under another match, it goes with that one and stays in its group. A group can't go into itself or into a group under it: that is an error, and no item moves. Groups can hold each other for at most 1,000 levels.

            The display order has each group just before its items, and the items of a group are together. So `find all` gives a group and then its items, and `find above` and `find below` give the neighbor in that order. An item and its group are in one layer: `layer set` with a group moves its items too, and with an item in a group it moves the item out of the group.

            The other commands with a group:

            - A tag of a group is not a tag of its items. `type` gives `group`, and `coords` gives an empty list.
            - `find closest`, `find overlapping`, `find enclosed`, and `pick` give the items in a group, and never the group. `pick -group` gives the group.
            - `delete` deletes the group and each item under it. `bbox` gives the box around the items under it.
            - `raise` and `lower` with no reference move an item to the top or the bottom of its own group. With a reference, the item goes next to the item of its own group that is the reference or holds it. If its group does not hold the reference, the item goes into the group of the reference, next to it.
            - `move`, `moveto`, `scale`, `rotate`, and `-state` do not change the items under a group: use a tag of the items, or `descendants`. A setter of `transform` with a group is an error. The bindings of a group do not run.
        }
        returns {A list of ids for `children` and `descendants`; an id or an empty string for `parent`; else an empty result.}
        see {{canvas create} {canvas pick} {canvas raise} {canvas layer}}
        example {
            canvas .gr
            .gr create group -tags house
            .gr create rectangle 10 30 50 60 -fill beige -parent house
            .gr create polygon 5 30 30 10 55 30 -fill brown
            .gr create oval 70 5 90 25 -fill yellow
            .gr group add house 3
            list [.gr find all] [.gr group children house] [.gr pick 30 50] [.gr pick 30 50 -group]
        } {{1 2 3 4} {2 3} 2 1}
        example {
            canvas .gr2
            .gr2 create group -tags outer
            .gr2 create group -tags inner -parent outer
            .gr2 create line 0 0 10 10 -parent inner
            set under [.gr2 group descendants outer]
            .gr2 group ungroup inner
            list $under [.gr2 group descendants outer] [.gr2 group parent 3]
        } {{2 3} 3 1}
        error {canvas .gr3; .gr3 create group; .gr3 create group -parent 1; .gr3 group add 2 1} {can't put item 1 into group 2: it is the group or holds it} NONE
        error {canvas .gr4; .gr4 create line 0 0 9 9; .gr4 group children 1} {"1" is not a group} NONE
        error {canvas .gr5; .gr5 group flip} {bad group subcommand "flip": must be add, children, descendants, parent, remove, or ungroup} {TCL LOOKUP INDEX option flip}
        option -above {
            type {string}
            summary {Puts the items just above that item of the group.}
        }
        option -below {
            type {string}
            summary {Puts the items just below that item of the group.}
        }
    }

    subcommand layer {
        since 1.0.0-beta.17
        synopsis {PATHNAME layer create NAME ?-above LAYER? ?-below LAYER? ?-visible BOOLEAN? ?-locked BOOLEAN? ?-space canvas|screen?}
        synopsis {PATHNAME layer configure NAME ?OPTION? ?VALUE OPTION VALUE ...?}
        synopsis {PATHNAME layer cget NAME OPTION}
        synopsis {PATHNAME layer names}
        synopsis {PATHNAME layer current ?NAME?}
        synopsis {PATHNAME layer move NAME above|below OTHER}
        synopsis {PATHNAME layer rename NAME NEWNAME}
        synopsis {PATHNAME layer delete NAME ?-into OTHER?}
        synopsis {PATHNAME layer of TAGORID}
        synopsis {PATHNAME layer items NAME}
        synopsis {PATHNAME layer set TAGORID NAME}
        summary {Puts the items in named layers, each with its own order, visibility, and lock.}
        description {
            A layer is a named part of the display order. It is no item: it has no id and no tags, so `find` and the tag search never give a layer. A canvas starts with one layer, `default`. The display order goes through the layers from the bottom, and the order of Tk holds inside each layer.

            - `create` makes a layer at the top, or just above or below another layer. The new layer becomes the current layer.
            - `current` gives the name of the current layer, or makes NAME current. A new item goes to the top of the current layer.
            - `names` gives the layers from the bottom. `move` puts a layer just above or below another one, with its items.
            - `configure` gives the options of a layer as a list of pairs, gives one option, or sets options. `cget` gives one option. `-visible 0` hides the items of the layer for each command, as `-state hidden` does. `-locked 1` keeps the items of the layer from `pick`, the bindings, and the snap targets, as `-state disabled` does, but they draw as `normal`, and `find` still gives them. `pick -locked` gives them. `-space screen` makes a layer for the marks and the guides of an editor: the coordinates of its items are window pixels, as `%x` and `%y`, so the zoom and the scroll of the view do not move them. Its items draw over the items of the other layers, in their order, `pick` and the bindings try them first at the window point, and `snap` takes no target from them. `find` and `bbox` give their coordinates as they are. The default is `-space canvas`.
            - `rename` gives a layer a new name. `delete` deletes a layer and its items, or with `-into` moves its items to the top of OTHER in their order. The last layer can't go.
            - `of` gives the layer of the first item that matches, or an empty string. `items` gives the items of a layer in display order. `set` moves each item that matches to the top of a layer, in their display order.

            `raise` and `lower` with no reference move an item to the top or the bottom of its own layer. With a reference in another layer, the item moves into the layer of the reference. A canvas uses no memory for layers until the first `layer` command that changes one. `history` records each change of the layers.
        }
        returns {A list for `names`, `items`, and `configure` with no option; a name for `current` and `of`; a value for `cget`; else an empty result.}
        see {{canvas pick} {canvas raise} {canvas lower}}
        example {
            canvas .ly
            set back [.ly create rectangle 0 0 50 50 -fill gray]
            .ly layer create marks
            set mark [.ly create oval 10 10 20 20 -fill red]
            .ly layer current default
            set late [.ly create rectangle 5 5 15 15 -fill blue]
            list [.ly find all] [.ly layer names] [.ly layer of $mark]
        } {{1 3 2} {default marks} marks}
        example {
            canvas .ly2
            .ly2 layer create top
            .ly2 create rectangle 0 0 50 50 -fill red
            .ly2 layer configure top -locked 1
            list [.ly2 pick 5 5] [.ly2 pick 5 5 -locked] [.ly2 layer cget top -locked]
        } {{} 1 1}
        example {
            canvas .ly8 -width 200 -height 100 -highlightthickness 0 -borderwidth 0
            .ly8 layer create marks -space screen
            set m [.ly8 create rectangle 10 10 30 30 -fill red]
            .ly8 configure -zoom 2
            list [.ly8 layer cget marks -space] [.ly8 pick 15 15] [.ly8 pick 7 7]
        } {screen 1 1}
        error {canvas .ly3; .ly3 layer create default} {layer "default" already exists} NONE
        error {canvas .ly4; .ly4 layer cget nosuch -visible} {layer "nosuch" doesn't exist} NONE
        error {canvas .ly5; .ly5 layer delete default} {can't delete the only layer} NONE
        error {canvas .ly6; .ly6 layer flip} {bad layer subcommand "flip": must be create, configure, cget, current, delete, items, move, names, of, rename, or set} NONE
        error {canvas .ly7; .ly7 layer configure default -opacity 1} {bad option "-opacity": must be -locked, -space, or -visible} NONE
        option -above {
            type {string}
            summary {Puts the new layer just above that layer.}
        }
        option -below {
            type {string}
            summary {Puts the new layer just below that layer.}
        }
        option -visible {
            type {boolean}
            summary {Shows or hides the items of the layer.}
        }
        option -locked {
            type {boolean}
            summary {Keeps the items of the layer from `pick`, the bindings, and the snap targets.}
        }
        option -space {
            type {canvas or screen}
            summary {Sets the coordinates of the items of the layer to canvas units or to window pixels.}
        }
        option -into {
            type {string}
            summary {Moves the items of the deleted layer to the top of that layer.}
        }
    }

    subcommand postscript {
        since 1.0.0-beta.10
        synopsis {PATHNAME postscript ?OPTION VALUE ...?}
        summary {Gives the items as Encapsulated PostScript.}
        description {
            Gives a page of Encapsulated PostScript, with the comments of the Document Structuring Conventions 3.0, for an area of the canvas. The area starts at `-x` and `-y`, in canvas units, and has the size `-width` by `-height`, in screen distances; each defaults to the part of the canvas in the window. A canvas that has never been shown has a window of 1 by 1, so give `-width` and `-height` or run `update` first.

            On the page, a point of the screen is 1/72 inch, from `tk scaling`, unless `-pagewidth` or `-pageheight` gives the size of the area on the page; with both, `-pagewidth` sets the scale. `-pagex` and `-pagey` give the point on the page, by default the middle of a letter page, and `-pageanchor` gives the point of the area that falls on it. `-rotate` with a true value turns the area for a landscape page. A distance on the page is a number of points, or a number with `c`, `i`, `m`, or `p`.

            `-colormode` is `color`, `gray`, or `monochrome`. `-colormap` names an array: an element with the name of a color, as an item option gives it, holds the PostScript that sets the color. `-fontmap` names an array: an element with the name of a font, as `-font` gives it, holds a PostScript font name and a size in points. The arrays are read in the frame of the caller.

            With `-file`, the page goes to a new file; with `-channel`, to an open channel. A bad distance on the page gives the message as the result, as in Tk 8.6.16.

            `-dialect` gives the form of the page. With `tk`, the default in the themes of Tk, the page has the prolog of the canvas of Tk and, for each item, the procedures, the words, and the digits that wish writes, such as `/Courier-Oblique findfont 12 scalefont ISOEncode setfont` and `DrawText` for a text. With `ztk`, the default in the other themes, the page has ztk's own prolog and drawing.

            The items and options that Tk does not have print in both forms. A path is `moveto`, `lineto`, `curveto`, and `closepath`, with `fill` or `eofill` by its `-fillrule`. A linear or a radial gradient of `canvas paint` is a `shfill`, so the page needs a printer of PostScript level 3 and has the comment `%%LanguageLevel: 3`. A `-transform`, and each `ztk::draw push` of a picture item, is a `concat`. PostScript has no opacity: an item with an opacity, a pattern, or a conic gradient, and a picture item with a text or an image, prints as an image with the items below it, at 2 pixels for each canvas unit. The image covers only the pixels that the item changes. The items below it show there in the colors of the screen, also with a `-colormap`. An item with `-clip` prints inside the shape of its clip, and the clip does not print; with a clip that has an outline or layers of paint, the item prints as an image.
        }
        returns {The PostScript, or an empty string with `-file` or `-channel`.}
        see {{canvas create} {tk scaling}}
        example {
            canvas .ps
            regexp {%%BoundingBox: ([^\n]*)} [.ps postscript -width 100 -height 50 -pagewidth 1i -pagex 0 -pagey 0 -pageanchor sw] -> box
            set box
        } {0 0 73 37} -note {100 by 50 pixels at 1 inch wide: 72 by 36 points, from the corner of the page.}
        example {
            canvas .ps2
            regexp {%%Orientation: (\S+)} [.ps2 postscript -width 10 -height 10 -rotate 1] -> orientation
            set orientation
        } Landscape
        example {
            canvas .ps4
            .ps4 create text 10 10 -text Hi -font {Courier 12}
            regexp {/\S+ findfont \d+ scalefont ISOEncode setfont} [.ps4 postscript -width 50 -height 20 -dialect tk] line
            set line
        } {/Courier findfont 12 scalefont ISOEncode setfont} -note {The form of Tk names the PostScript font and its size in points.}
        error {canvas .ps5; .ps5 postscript -dialect pdf} {bad dialect "pdf": must be tk or ztk} {NONE}
        error {canvas .ps3; .ps3 postscript -bogus 1} {unknown option "-bogus"} {TK LOOKUP OPTION -bogus}
    }

    subcommand raise {
        synopsis {PATHNAME raise TAGORID ?ABOVE?}
        summary {Moves items higher in the order of the display.}
        description {
            Moves the items of TAGORID above the highest item of ABOVE, or above each other item with no ABOVE. The items keep their order among themselves.

            For an item in a group, `raise` with no ABOVE stays in the group, and a group moves with each item under it. See `group` for the rules with an ABOVE.
        }
        returns {An empty string.}
        see {{canvas lower}}
        example {
            canvas .ra
            .ra create rectangle 0 0 10 10
            .ra create oval 0 0 10 10
            .ra raise 1
            .ra find all
        } {2 1}
        error {canvas .ra2; .ra2 create oval 0 0 1 1; .ra2 raise 1 99} {tagOrId "99" doesn't match any items} {TK CANVAS ITEM} -tcl 8.6
        example {
            canvas .ra9
            .ra9 create oval 0 0 1 1
            .ra9 raise 1 99
        } {} -tcl 9.1
        error {canvas .ra3; .ra3 raise} {wrong # args: should be ".ra3 raise tagOrId ?aboveThis?"} {TCL WRONGARGS}
    }

    subcommand rchars {
        synopsis {PATHNAME rchars TAGORID FIRST LAST TEXT}
        summary {Replaces characters of a text item, or coordinates of a line, a polygon, or a path.}
        description {
            Replaces the characters or the coordinates from FIRST to LAST, both included, with TEXT. For a line, a polygon, or a `path`, TEXT is a list of coordinates.
        }
        returns {An empty string.}
        see {{canvas dchars} {canvas insert}}
        example {
            canvas .rc
            .rc create text 0 0 -text abcdef
            .rc rchars 1 0 1 YZ
            .rc itemcget 1 -text
        } YZcdef
        error {canvas .rc2; .rc2 rchars} {wrong # args: should be ".rc2 rchars tagOrId first last string"} {TCL WRONGARGS}
    }

    subcommand scale {
        synopsis {PATHNAME scale TAGORID X0 Y0 SX SY}
        summary {Scales the coordinates of the items about a point.}
        description {
            Changes each coordinate of each item of TAGORID: the distance from X0 is multiplied by SX, and the distance from Y0 by SY. The width of a line and the size of a text stay the same.
        }
        returns {An empty string.}
        see {{canvas move}}
        example {
            canvas .sc
            .sc create rectangle 10 10 20 20
            .sc scale 1 0 0 2 2
            .sc coords 1
        } {20.0 20.0 40.0 40.0}
        error {canvas .sc2; .sc2 scale} {wrong # args: should be ".sc2 scale tagOrId xOrigin yOrigin xScale yScale"} {TCL WRONGARGS}
    }

    subcommand rotate {
        since 1.0.0-beta.10
        synopsis {PATHNAME rotate TAGORID X Y ANGLE}
        summary {Turns the coordinates of the items around a point.}
        description {
            Turns the coordinates of each item of TAGORID by ANGLE degrees anticlockwise on the screen around the point X,Y, as in Tk 9. A line and a polygon turn each point. A rectangle, an oval, and an arc keep their shape: the center turns, and the corners move with it. A text, an image, a bitmap, and a window turn their one point; the `-angle` of a text stays.
        }
        returns {An empty string.}
        see {{canvas scale} {canvas move}}
        example {
            canvas .rt
            .rt create line 10 0 20 0
            .rt rotate 1 0 0 90
            lmap v [.rt coords 1] {expr {round($v)}}
        } {0 -10 0 -20}
        example {
            canvas .rt2
            .rt2 create rectangle 10 -2 20 2
            .rt2 rotate 1 0 0 90
            lmap v [.rt2 coords 1] {expr {round($v)}}
        } {-5 -17 5 -13} -note {The rectangle keeps its shape and moves.}
        error {canvas .rt3; .rt3 rotate} {wrong # args: should be ".rt3 rotate tagOrId x y angle"} {TCL WRONGARGS}
    }

    subcommand scan {
        synopsis {PATHNAME scan mark X Y}
        synopsis {PATHNAME scan dragto X Y ?GAIN?}
        summary {Scrolls the canvas by a drag of the mouse.}
        description {
            `scan mark` keeps the point X,Y and the current view. `scan dragto` then scrolls the view by GAIN times the distance from that mark to X,Y. The default GAIN is 10.
        }
        returns {An empty string.}
        see {{canvas xview}}
        example {
            canvas .sn
            .sn scan mark 0 0
            .sn scan dragto 10 10 1
        } {}
        error {canvas .sn2; .sn2 scan bogus 1 1} {bad scan option "bogus": must be mark or dragto} {TCL LOOKUP INDEX {scan option} bogus} -tcl 8.6
        error {canvas .sn2; .sn2 scan bogus 1 1} {bad scan option "bogus": must be dragto or mark} {TCL LOOKUP INDEX {scan option} bogus} -tcl 9.1
    }

    subcommand select {
        synopsis {PATHNAME select adjust TAGORID INDEX}
        synopsis {PATHNAME select clear}
        synopsis {PATHNAME select from TAGORID INDEX}
        synopsis {PATHNAME select item}
        synopsis {PATHNAME select to TAGORID INDEX}
        summary {Reads or changes the selected text of a text item.}
        description {
            A canvas has at most one selection, in one text item:

            - `adjust`: moves the end of the selection that is nearer to INDEX to INDEX.
            - `clear`: removes the selection.
            - `from`: sets the anchor of the selection at INDEX of the item.
            - `item`: gives the ID of the item with the selection, or an empty string.
            - `to`: selects the characters between the anchor and INDEX.
        }
        returns {An item ID for `item`, else an empty string.}
        see {{canvas index}}
        example {
            canvas .sl
            .sl create text 10 10 -text abcdef
            .sl select from 1 1
            .sl select to 1 3
            list [.sl select item] [.sl index 1 sel.first] [.sl index 1 sel.last]
        } {1 1 3}
        error {canvas .sl2; .sl2 select bogus} {bad select option "bogus": must be adjust, clear, from, item, or to} {TCL LOOKUP INDEX {select option} bogus}
    }

    subcommand type {
        synopsis {PATHNAME type TAGORID}
        summary {Gives the type of an item.}
        description {
            Gives the type of the first item of TAGORID, such as `rectangle` or `text`. An ID with no item gives an empty string.
        }
        returns {An item type, or an empty string.}
        see {{canvas create}}
        example {
            canvas .ty
            .ty create oval 0 0 10 10
            .ty type 1
        } oval
        error {canvas .ty2; .ty2 type} {wrong # args: should be ".ty2 type tag"} {TCL WRONGARGS}
    }

    subcommand view {
        since 1.0.0-beta.15
        synopsis {PATHNAME view zoom ?FACTOR ?X Y??}
        synopsis {PATHNAME view box ?X0 Y0 X1 Y1?}
        synopsis {PATHNAME view center X Y}
        synopsis {PATHNAME view map X Y}
        synopsis {PATHNAME view unmap X Y}
        synopsis {PATHNAME view bind ?-wheel BOOLEAN? ?-pinch BOOLEAN? ?-drag BUTTON?}
        summary {Zooms the view, and maps between the window and the canvas.}
        description {
            Window points are in logical pixels from the top-left corner of the window, as `%x` and `%y` of an event. Canvas points are in canvas units.

            - `zoom`: gives `-zoom`. With FACTOR, multiplies it, and the canvas point under the window point X Y stays under it (the top-left corner with no point). A pinch or the wheel calls it for each step.
            - `box`: gives the part of the canvas in the window. With a box, sets the zoom that shows all of it and puts its center at the center of the window.
            - `center`: puts the canvas point X Y at the center of the window.
            - `map`: the canvas point of the window point X Y. `unmap`: the window point of the canvas point X Y.
            - `bind`: turns the ready bindings of the view on or off. `-wheel 1` zooms with the wheel around the pointer, in place of the scroll. With Shift the wheel still scrolls. `-pinch 1` zooms with two fingers around the point between them, and the view follows that point. With `-drag 1` too, one finger moves the view and two zoom. `-drag BUTTON` moves the view with that button, from 1 to 5, and 0 turns it off. An option that is not given stays as it is. With no option, gives the three of them.

            The bindings of `bind` are on tags of their own in `bindtags`, before the class of the canvas. A binding of the canvas itself runs first, and its `break` stops them. A `-drag` with a button that also moves items moves both, so take a button that the items leave free.

            With a `-scrollregion`, the view stays inside the region.
        }
        returns {The zoom for `zoom`, a list of 4 numbers for `box` with no box, a list of 2 numbers for `map` and `unmap`, a list of options and values for `bind` with no option, or an empty string.}
        see {{canvas canvasx} {canvas xview}}
        example {
            canvas .vw -width 400 -height 300 -highlightthickness 0 -borderwidth 0
            .vw view zoom 2 100 100
            .vw view map 100 100
        } {100.0 100.0}
        example {
            canvas .vb
            .vb view bind -wheel 1 -pinch 1 -drag 2
            .vb view bind
        } {-wheel 1 -pinch 1 -drag 2}
        error {canvas .vw2; .vw2 view zoom 0} {bad zoom factor "0": must be above 0} {NONE}
        error {canvas .vw3; .vw3 view spin} {bad view option "spin": must be zoom, box, center, map, unmap, or bind} {NONE}
        option -wheel {
            type {boolean}
            summary {With `bind`: the wheel zooms around the pointer.}
        }
        option -pinch {
            type {boolean}
            summary {With `bind`: two fingers zoom around the point between them.}
        }
        option -drag {
            type {integer}
            summary {With `bind`: the mouse button that moves the view, or 0.}
        }
    }

    subcommand xview {
        synopsis {PATHNAME xview}
        synopsis {PATHNAME xview moveto FRACTION}
        synopsis {PATHNAME xview scroll N WHAT}
        summary {Reads or changes the horizontal view of the canvas.}
        description {
            With no argument, gives two fractions: the first and the last visible part of the width of `-scrollregion`, from 0 to 1. `moveto` shows the region from FRACTION. `scroll` moves the view by N `units` (of `-xscrollincrement`), N `pages`, or N `pixels`. With no `-scrollregion`, the fractions are 0 and 1, and a scroll moves the view with no limit.
        }
        returns {Two fractions with no argument, else an empty string.}
        see {{canvas yview} scrollbar}
        example {
            canvas .xv
            .xv xview
        } {0.0 1.0}
        error {canvas .xv2; .xv2 xview bogus} {unknown option "bogus": must be moveto or scroll} {TCL LOOKUP INDEX option bogus} -tcl 8.6
        error {canvas .xv2; .xv2 xview bogus} {wrong # args: should be ".xv2 xview moveto|scroll args"} {TCL WRONGARGS} -tcl 9.1
    }

    subcommand yview {
        synopsis {PATHNAME yview}
        synopsis {PATHNAME yview moveto FRACTION}
        synopsis {PATHNAME yview scroll N WHAT}
        summary {Reads or changes the vertical view of the canvas.}
        description {
            With no argument, gives two fractions: the first and the last visible part of the height of `-scrollregion`, from 0 to 1. `moveto` shows the region from FRACTION. `scroll` moves the view by N `units` (of `-yscrollincrement`), N `pages`, or N `pixels`.
        }
        returns {Two fractions with no argument, else an empty string.}
        see {{canvas xview} scrollbar}
        example {
            canvas .yv -scrollregion {0 0 100 2000}
            pack .yv
            update
            llength [.yv yview]
        } 2
        error {canvas .yv2; .yv2 yview moveto} {wrong # args: should be ".yv2 yview moveto fraction"} {TCL WRONGARGS}
    }

    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the canvas.}
        description {
            Gives the value of OPTION, with its full name or a short form such as `-bg`.
        }
        returns {The value of the option.}
        see {{canvas configure}}
        example {
            canvas .cg -width 300
            .cg cget -width
        } 300
        error {canvas .cg2; .cg2 cget -foo} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
        error {canvas .cg3; .cg3 cget} {wrong # args: should be ".cg3 cget option"} {TCL WRONGARGS}
    }

    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure -all}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the canvas.}
        description {
            With no argument, gives a list with an entry for each option of Tk, in the order of Tk. `-all` gives the option of ztk too: `-zoom`. With one OPTION, gives its entry, also for an option of ztk: the option, its database name, its database class, the default, and the value. A short form such as `-bd` has the entry `{-bd -borderwidth}`.

            With pairs of options and values, sets each option in order and gives an empty string. A bad value stops at that option with an error.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{canvas cget}}
        example {
            canvas .cf -width 300
            .cf configure -width
        } {-width width Width 10c 300}
        example {
            canvas .cf2
            llength [.cf2 configure]
        } 29
        example {
            canvas .cfa
            llength [.cfa configure -all]
        } 31
        error {canvas .cf3; .cf3 configure -relief flat -cursor} {value for "-cursor" missing} {TK VALUE_MISSING}
        error {canvas .cf4; .cf4 configure -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    }
}
