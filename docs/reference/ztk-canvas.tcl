# The reference of the command ztk::canvas. The format is the format of
# ztcl (docs/dev/reference-format.md in the ztcl repository).

command ztk::canvas {
    area widgets
    kind command
    since 1.0.0-beta.17
    synopsis {ztk::canvas select|selection|rulers|drag PATHNAME ?ARG ...?}
    summary {Gives a canvas the tools of an editor: a selection, handles that scale it, a marquee, rulers, and a drag with snap.}
    description {
        The tools work on a canvas with the mouse. The selection is the items with a tag, `selected` by default, so `find withtag selected`, `move selected`, and the other subcommands of the canvas work on it. The tools use only the subcommands of the canvas, and a script can change the selection at each time.

        The rulers and the guides of a snap draw in locked layers with `-space screen`, `ztk::rulers` and `ztk::feedback`, so the view does not move them and `pick` and `snap` do not see them. `canvas layer names` lists these layers.

        The handles, the marquee, the rulers, the guides, and the tag of the selection are no change of the drawing: `canvas history` and `<<CanvasChanged>>` do not see them. A move or a scale with the mouse is a change of the items, and with `canvas history` on, the release closes a step "Move" or "Scale".
    }
    see {{canvas pick} {canvas history} {canvas bbox}}
    example {
        canvas .eg
        .eg create rectangle 10 10 50 50 -fill red
        ztk::canvas select .eg -marquee overlapping
        ztk::canvas selection .eg set all
        .eg move selected 5 5
        .eg coords 1
    } {15.0 15.0 55.0 55.0}
    error {ztk::canvas} {wrong # args: should be "ztk::canvas select|selection|rulers|drag pathName ?arg ...?"} {TCL WRONGARGS}
    error {ztk::canvas select .} {"." is not a canvas} NONE

    subcommand select {
        synopsis {ztk::canvas select PATHNAME ?-tag TAG? ?-handles BOOLEAN? ?-rotate BOOLEAN? ?-groups PATTERN? ?-marquee enclosed|overlapping|none? ?-command COMMAND? ?-snap OPTIONS? ?-nosnapkey KEY?}
        synopsis {ztk::canvas select PATHNAME off}
        summary {Turns the tools of the selection on or off, or changes their options.}
        description {
            Puts the bind tag `ZtkCanvasSelect` after the canvas in its bind tags, so the bindings of a script on the canvas and on its items still run. Then:

            - A press of button 1 picks the top item at the pointer, with the hit test of `canvas pick`. An item that is not in the selection becomes the selection, and Shift adds it. A press with Shift on a selected item takes it away. A drag moves the selection with `canvas move`.
            - With `-handles 1` (the default), eight squares and a dashed box show the `bbox` of the selection. A drag of a square scales the selection about the opposite square with `canvas scale`, on one axis for a square in the middle of an edge. The squares are 7 window pixels at each zoom, with the tag `ztk::handle`.
            - With `-rotate 1`, a round handle on a stem above the box turns the selection about the center of the box at the press, with `canvas transform TAG rotate`. With Shift, the angle goes in steps of 15 degrees. The handle has the tags `ztk::handle` and `ztk::handler`. The default is 0.
            - `-groups PATTERN` makes groups of tags: a press or the marquee on an item with a tag that matches the glob PATTERN, such as `group:*`, selects each item with that tag, and Shift on a selected item takes its groups away. Group items with `canvas addtag`, and ungroup them with `canvas dtag`. The default is no groups.
            - A press on no item clears the selection, and with Shift keeps it. With `-marquee enclosed` (the default) or `overlapping`, a drag then shows a dashed rectangle, and at the release the shown items in it that are not disabled join the selection. `none` turns the marquee off.
            - `-snap OPTIONS` snaps a move of the selection: OPTIONS are options of `canvas snap`, such as `-smart {edge center gap}`, and the box of the selection at the press looks for the targets with `-box`, with the selection left out. The guides of the snap show while the drag runs. While the key of `-nosnapkey` is down (`Alt` by default, Option on macOS; also `Command`, `Control`, `Option`, `Shift`, or `none`), the move does not snap.
            - `-tag` names the tag of the selection. `-command` runs with the path of the canvas added, after each change of the selection and after each move or scale.

            A second call changes the options. `off` takes the bind tag, the handles, and the tools away, and keeps the tag of the selection on the items.
        }
        returns {An empty string.}
        example {
            canvas .ed
            .ed create rectangle 10 10 50 50 -fill red
            ztk::canvas select .ed
            ztk::canvas selection .ed set 1
            list [ztk::canvas selection .ed] [llength [.ed find withtag ztk::handle]] [lsearch [bindtags .ed] ZtkCanvasSelect]
        } {1 9 1}
        error {canvas .ed2; ztk::canvas select .ed2 -marquee box} {bad marquee "box": must be enclosed, overlapping, or none} NONE
        example {
            toplevel .ed4
            pack [canvas .ed4.c -width 200 -height 200 -highlightthickness 0 -borderwidth 0]
            .ed4.c create rectangle 10 10 50 50 -fill gray -tags group:1
            .ed4.c create rectangle 60 10 90 50 -fill gray -tags group:1
            ztk::canvas select .ed4.c -groups group:* -rotate 1
            update
            event generate .ed4.c <ButtonPress-1> -x 20 -y 20
            event generate .ed4.c <ButtonRelease-1> -x 20 -y 20
            list [ztk::canvas selection .ed4.c] [llength [.ed4.c find withtag ztk::handler]]
        } {{1 2} 1}
        error {canvas .ed3; ztk::canvas select .ed3 -size 9} {bad option "-size": must be -command, -groups, -handles, -marquee, -nosnapkey, -rotate, -snap, or -tag} {TCL LOOKUP INDEX option -size}
        option -tag {
            type {string}
            summary {Names the tag of the selection.}
        }
        option -handles {
            type {boolean}
            summary {Shows the handles that scale the selection.}
        }
        option -rotate {
            type {boolean}
            summary {Shows the handle that turns the selection.}
        }
        option -groups {
            type {pattern}
            summary {Selects each item with a tag that matches this glob pattern together.}
        }
        option -marquee {
            type {enclosed, overlapping, or none}
            summary {Sets the marquee that selects the items in a dragged rectangle.}
        }
        option -command {
            type {script}
            summary {Runs after each change of the selection and after each move or scale.}
        }
        option -snap {
            type {list}
            summary {Snaps a move of the selection with these options of `canvas snap`.}
        }
        option -nosnapkey {
            type {string}
            summary {Names the key that turns the snap off.}
        }
    }

    subcommand selection {
        synopsis {ztk::canvas selection PATHNAME ?clear|set IDS|add IDS|remove IDS?}
        summary {Gives or changes the selection.}
        description {
            With no other word, gives the IDs of the selected items in the order of the display list. `clear` empties the selection, `set` makes the items IDS the selection, `add` adds them, and `remove` takes them away. IDS is a list of IDs or tags. A change draws the handles again and runs `-command`.
        }
        returns {A list of IDs, or an empty string.}
        example {
            canvas .es
            .es create oval 0 0 10 10
            .es create oval 20 0 30 10
            ztk::canvas select .es
            ztk::canvas selection .es add {1 2}
            ztk::canvas selection .es remove 1
            ztk::canvas selection .es
        } {2}
        error {canvas .es2; ztk::canvas selection .es2 spin} {wrong # args: should be "ztk::canvas selection pathName ?clear|set ids|add ids|remove ids?"} {TCL WRONGARGS}
    }

    subcommand rulers {
        synopsis {ztk::canvas rulers PATHNAME ?-size PIXELS?}
        synopsis {ztk::canvas rulers PATHNAME off}
        summary {Shows rulers along the top and the left of a canvas.}
        description {
            Draws a ruler along the top and one along the left of the window, `-size` window pixels wide (20 by default, from 8 to 100). The marks are in canvas units: a labeled mark at each step, the smallest of 1, 2, or 5 times a power of 10 that is 50 window pixels or more at the zoom, and smaller marks between. The rulers follow each scroll, zoom, and change of the size of the window. Their items have the tag `ztk::ruler`, in the layer `ztk::rulers`. `off` takes them away.
        }
        returns {An empty string.}
        example {
            canvas .ru -width 300 -height 200
            ztk::canvas rulers .ru
            list [lsearch [.ru layer names] ztk::rulers] [.ru layer cget ztk::rulers -space] [expr {[llength [.ru find withtag ztk::ruler]] > 0}]
        } {1 screen 1}
        error {canvas .ru2; ztk::canvas rulers .ru2 -size 2} {the size must be from 8 to 100 pixels} NONE
        error {canvas .ru3; ztk::canvas rulers .ru3 -color red} {bad option "-color": must be -size} {TCL LOOKUP INDEX option -color}
        option -size {
            type {integer}
            summary {Sets the width of the rulers in window pixels.}
        }
    }

    subcommand drag {
        synopsis {ztk::canvas drag PATHNAME TAGORID ?-snap OPTIONS? ?-nosnapkey KEY?}
        synopsis {ztk::canvas drag PATHNAME off}
        summary {Lets the mouse drag the items of a tag, with snap.}
        description {
            Binds a press, a motion, and a release of button 1 on the items of TAGORID, added to the bindings that are there. A drag of such an item moves it, or the selection of `select` when the item is in it. With `-snap`, the box of the moving items snaps as for `select -snap`, and the guides show while the drag runs. `-nosnapkey` names the key that turns the snap off. With `canvas history` on, the release closes a step "Move". A second call replaces the first. `off` takes the bindings away.
        }
        returns {An empty string.}
        example {
            canvas .dr
            .dr create rectangle 0 0 10 10 -tags box
            ztk::canvas drag .dr box -snap {-smart {edge center}}
            string match *dragpress* [.dr bind box <ButtonPress-1>]
        } {1}
        error {canvas .dr2; ztk::canvas drag .dr2 box -nosnapkey Hyper} {bad key "Hyper": must be Alt, Command, Control, Option, Shift, or none} NONE
        error {canvas .dr3; ztk::canvas drag .dr3 box -speed 2} {bad option "-speed": must be -nosnapkey or -snap} {TCL LOOKUP INDEX option -speed}
        option -snap {
            type {list}
            summary {Snaps the box of the moving items with these options of `canvas snap`.}
        }
        option -nosnapkey {
            type {string}
            summary {Names the key that turns the snap off.}
        }
    }
}
