# The reference of the widget ztk::chart. The format is the format of
# ztcl (docs/dev/reference-format.md in the ztcl repository).

command ztk::chart {
    area widgets
    kind widget
    since 1.0.0-beta.30
    synopsis {ztk::chart PATHNAME ?OPTION VALUE ...?}
    summary {Makes a chart: bars and lines over a category axis and a value axis, with a title and a legend.}
    description {
        Makes a chart with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. The data of a chart is a list of series: `PATHNAME series add` makes one, with its kind, its values, and its label. Each value is a number, or an empty word for a gap.

        The categories of `-categories` are the slots of the category axis, from left to right. The bars of a slot share 70% of its width, with a gap of 2 pixels between them, and have round ends away from zero. A line joins the middles of the slots, and breaks at a gap. A line draws over the bars, so bars with an average line are one chart.

        The value axis gets round ticks, in steps of 1, 2, or 5 times a power of ten, with about one tick for each 40 pixels of height. A chart with a bar series starts its axis at zero. `-ymin` and `-ymax` set the ends.

        The series take the 8 colors of a palette in a fixed order, with darker steps on a dark background, so the colors of a chart do not change when a series after them goes away. `-color` of a series sets its own color. The text has the foreground of the style, and the grid a light form of it.

        A legend shows the label of each series when there are 2 or more. The class of the widget is `Chart`, and its role for a screen reader is an image, with `-title` as its name and `-summary` as its description.

        The chart is a kind of the native API, in each language:

        | Language | Name |
        |---|---|
        | Zig | `ztk.Chart`, with `addSeries`, `setSeries`, `deleteSeries`, `seriesCount`, and `seriesName` |
        | C | `ztk_chart_options` and the `ztk_chart_*` functions of `ztk/chart.h` |
        | Go | `ChartOptions` and the methods of `Chart` |
        | Rust | `ztk::widgets::Chart` and `ChartOptions` |

        All platforms have it: Windows, macOS, Linux, the web, iOS, Android, and headless.
    }
    returns {The path name of the chart.}
    see {canvas}
    example {
        ztk::chart .c -title "Tickets per day" -categories {Mon Tue Wed Thu Fri}
        .c series add open -values {3 5 2 6 4} -label Open
        .c series add closed -values {1 2 4 3 5} -label Closed
        .c series add avg -kind line -values {2 3.5 3 4.5 4.5} -label Average -dash 1
        pack .c -fill both -expand 1
        .c series names
    } {open closed avg}
    example {winfo class [ztk::chart .cls]} Chart
    error {ztk::chart} {wrong # args: should be "ztk::chart pathName ?-option value ...?"} {TCL WRONGARGS}
    error {ztk::chart .bad -legend loud} {bad legend "loud": must be bottom, top, right, or none} {TCL LOOKUP INDEX legend loud}
    error {ztk::chart .bad2 -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    option -background {
        value COLOR
        type color
        default {from the style}
        dbname background
        dbclass Background
        summary {The fill behind the chart.}
        description {
            The fill behind the chart. A dark fill gives the series the dark steps of the palette. The short form is `-bg`.
        }
        example {
            ztk::chart .bg -background #202020
            .bg cget -background
        } {#202020}
        error {ztk::chart .bg2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -categories {
        value LIST
        type string
        default {}
        dbname categories
        dbclass Categories
        summary {The names of the slots of the category axis.}
        description {
            A list with a name for each slot, from left to right. Value N of each series is in slot N. When a series has more values than the list has names, the slots after the last name have no label. When a name does not fit its slot, the axis shows every second name, or fewer.
        }
        example {
            ztk::chart .ca -categories {Q1 Q2 Q3 Q4}
            llength [.ca cget -categories]
        } 4
        noerrors {Each string is stored; a value that is not a list shows no labels.}
    }
    option -cursor {
        value CURSOR
        type cursor
        default {}
        dbname cursor
        dbclass Cursor
        summary {The cursor over the chart.}
        description {
            The name of the cursor that shows while the pointer is over the chart. An empty value uses the cursor of the parent.
        }
        example {
            ztk::chart .cu -cursor crosshair
            .cu cget -cursor
        } crosshair
        noerrors {An option with a value that is not a cursor name is stored as given, as for each other widget of ztk.}
    }
    option -font {
        value FONT
        type font
        default TkDefaultFont
        dbname font
        dbclass Font
        summary {The font of the title, the labels, and the legend.}
        description {
            The font of each text of the chart.
        }
        example {
            ztk::chart .ft -font TkSmallCaptionFont
            .ft cget -font
        } TkSmallCaptionFont
        noerrors {The widget stores the font name as given and resolves it when it draws.}
    }
    option -foreground {
        value COLOR
        type color
        default {from the style}
        dbname foreground
        dbclass Foreground
        summary {The color of the text and the axes.}
        description {
            The color of the title, the labels, the legend, and the line at zero. The grid has this color at a low alpha. The short form is `-fg`.
        }
        example {
            ztk::chart .fg -foreground #333333
            .fg cget -foreground
        } {#333333}
        error {ztk::chart .fg2 -foreground nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -height {
        value PIXELS
        type pixels
        default 240
        dbname height
        dbclass Height
        summary {The height that the chart asks for.}
        description {
            The height that the chart asks of its geometry manager. With `-fill both`, the chart fills the space that it gets.
        }
        example {
            ztk::chart .h -height 180
            .h cget -height
        } 180
        error {ztk::chart .h2 -height tall} {bad screen distance "tall"} {TK VALUE PIXELS} -tcl 8.6
        error {ztk::chart .h2 -height tall} {expected screen distance but got "tall"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -legend {
        look {bottom top right none} -with {-title Legend}
        value PLACE
        type string
        default bottom
        dbname legend
        dbclass Legend
        values {bottom top right none}
        choice bottom {One row below the plot.}
        choice top {One row above the plot, below the title.}
        choice right {One column at the right of the plot.}
        choice none {No legend.}
        summary {The place of the legend.}
        description {
            The place of the legend. A chart with one series shows no legend: its title names it.
        }
        example {
            ztk::chart .lg -legend right
            .lg cget -legend
        } right
        error {ztk::chart .lg2 -legend loud} {bad legend "loud": must be bottom, top, right, or none} {TCL LOOKUP INDEX legend loud}
    }
    option -summary {
        value TEXT
        type string
        default {}
        dbname summary
        dbclass Summary
        summary {The description of the chart for a screen reader.}
        description {
            A sentence that says what the chart shows, such as the trend and the largest value. A screen reader reads it after the title.
        }
        example {
            ztk::chart .su -summary "Open tickets peak on Thursday."
            .su cget -summary
        } {Open tickets peak on Thursday.}
        noerrors {Each string is a valid summary.}
    }
    option -takefocus {
        value BOOLEAN
        type string
        default 0
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key moves the focus to the chart.}
        description {
            A chart gets no focus, so the default is 0.
        }
        example {
            ztk::chart .tf
            .tf cget -takefocus
        } 0
        noerrors {The option stores each value as given, as in Tk.}
    }
    option -title {
        value TEXT
        type string
        default {}
        dbname title
        dbclass Title
        summary {The title above the chart.}
        description {
            One line above the plot. A screen reader reads it as the name of the chart.
        }
        example {
            ztk::chart .ti -title Revenue
            .ti cget -title
        } Revenue
        noerrors {Each string is a valid title.}
    }
    option -width {
        value PIXELS
        type pixels
        default 360
        dbname width
        dbclass Width
        summary {The width that the chart asks for.}
        description {
            The width that the chart asks of its geometry manager.
        }
        example {
            ztk::chart .w -width 500
            .w cget -width
        } 500
        error {ztk::chart .w2 -width wide} {bad screen distance "wide"} {TK VALUE PIXELS} -tcl 8.6
        error {ztk::chart .w2 -width wide} {expected screen distance but got "wide"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -yformat {
        value FORMAT
        type string
        default auto
        dbname yFormat
        dbclass YFormat
        values {auto plain short percent}
        choice auto {The short form when the step of the ticks is 1000 or more, else the plain form.}
        choice plain {The number with no zeros at the end of its decimals, such as 2.5.}
        choice short {A thousand as K, a million as M, a billion as G, such as 1.2K.}
        choice percent {The value times 100 with a percent sign, for values from 0 to 1.}
        summary {The form of the labels of the value axis.}
        description {
            The form of the numbers at the ticks of the value axis.
        }
        example {
            ztk::chart .yf -yformat short
            .yf cget -yformat
        } short
        error {ztk::chart .yf2 -yformat x} {bad yformat "x": must be auto, plain, short, or percent} {TCL LOOKUP INDEX yformat x}
    }
    option -ymax {
        value NUMBER
        type string
        default {}
        dbname yMax
        dbclass YMax
        summary {The top of the value axis.}
        description {
            The top of the value axis. An empty value gives the tick at or above the largest value.
        }
        example {
            ztk::chart .ya -ymax 100
            .ya cget -ymax
        } 100
        noerrors {A value that is not a number is stored, and the axis gets its top from the data.}
    }
    option -ymin {
        value NUMBER
        type string
        default {}
        dbname yMin
        dbclass YMin
        summary {The bottom of the value axis.}
        description {
            The bottom of the value axis. An empty value gives the tick at or below the least value, and zero for a bar series with no value below zero.
        }
        example {
            ztk::chart .yi -ymin 50
            .yi cget -ymin
        } 50
        noerrors {A value that is not a number is stored, and the axis gets its bottom from the data.}
    }
    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the chart.}
        description {
            Gives the value of OPTION, with its full name. A short form such as `-fg` works.
        }
        returns {The value of the option.}
        see {{ztk::chart configure}}
        example {
            ztk::chart .cg -title Sales
            .cg cget -title
        } Sales
        error {ztk::chart .cg2; .cg2 cget -nope} {unknown option "-nope"} {TK LOOKUP OPTION -nope}
    }
    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the chart.}
        description {
            With no argument, gives a list with an entry for each option. With one OPTION, gives its entry. With pairs of options and values, sets each option in order and gives an empty string.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{ztk::chart cget}}
        example {
            ztk::chart .cf
            .cf configure -legend top
            .cf cget -legend
        } top
        error {ztk::chart .cf2; .cf2 configure -legend loud} {bad legend "loud": must be bottom, top, right, or none} {TCL LOOKUP INDEX legend loud}
    }
    subcommand series {
        synopsis {PATHNAME series add NAME ?OPTION VALUE ...?}
        synopsis {PATHNAME series configure NAME ?OPTION VALUE ...?}
        synopsis {PATHNAME series cget NAME OPTION}
        synopsis {PATHNAME series delete NAME}
        synopsis {PATHNAME series names}
        summary {Adds, changes, reads, and deletes the series of the chart.}
        description {
            `add` makes the series NAME after the others, and `configure` changes the options of a series that it gives. `cget` gives one option of a series, `delete` deletes a series, and `names` gives the names of the series in their order.

            The options of a series:

            | Option | Value |
            |---|---|
            | `-kind` | `bar` (the default) or `line` |
            | `-values` | a list of numbers, with an empty word for a gap |
            | `-label` | the name in the legend; the default is NAME |
            | `-color` | a color of Tk, or an empty string for the color of the palette |
            | `-dash` | a boolean: a dashed line, for a target or an average |
        }
        returns {An empty string, the value of an option, or the list of names.}
        example {
            ztk::chart .se
            .se series add a -values {1 2 {} 4}
            .se series add b -kind line -values {2 2 3 3}
            .se series configure a -label Actual
            .se series delete b
            list [.se series names] [.se series cget a -label] [.se series cget a -values]
        } {a Actual {1 2 {} 4}}
        error {ztk::chart .se2; .se2 series fly a} {bad series operation "fly": must be add, cget, configure, delete, or names} {TCL LOOKUP INDEX operation fly}
        error {ztk::chart .se3; .se3 series add a -kind pie} {bad kind "pie": must be bar or line} {TCL LOOKUP INDEX kind pie}
        error {ztk::chart .se4; .se4 series add a -values {1 x}} {expected a number or "" but got "x"} {TCL VALUE NUMBER}
        error {ztk::chart .se5; .se5 series add a; .se5 series add a} {series "a" exists} {TK SERIES EXISTS a}
        error {ztk::chart .se6; .se6 series delete a} {no series "a"} {TK LOOKUP SERIES a}
        error {ztk::chart .se9; .se9 series add a; .se9 series add b; .se9 series delete a b} {wrong # args: should be ".se9 series delete name"} {TCL WRONGARGS}
        error {ztk::chart .se10; .se10 series names a} {wrong # args: should be ".se10 series names"} {TCL WRONGARGS}
        error {ztk::chart .se7; .se7 series add a -color nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
        error {ztk::chart .se8; .se8 series add a -foo 1} {unknown option "-foo": must be -color, -dash, -kind, -label, or -values} {TK LOOKUP OPTION -foo}
    }
}
