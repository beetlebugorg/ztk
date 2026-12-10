# The reference of the command ztk::canvas. The format is the format of
# ztcl (docs/dev/reference-format.md in the ztcl repository).

command ztk::canvas {
    area widgets
    kind command
    since 1.0.0-beta.17
    synopsis {ztk::canvas select|selection PATHNAME ?ARG ...?}
    summary {Gives a canvas the tools of an editor: a selection, handles that scale it, and a marquee.}
    description {
        The tools work on a canvas with the mouse. The selection is the items with a tag, `selected` by default, so `find withtag selected`, `move selected`, and the other subcommands of the canvas work on it. The tools use only the subcommands of the canvas, and a script can change the selection at each time.

        The handles, the marquee, and the tag of the selection are no change of the drawing: `canvas history` and `<<CanvasChanged>>` do not see them. A move or a scale with the mouse is a change of the items, and with `canvas history` on, the release closes a step "Move" or "Scale".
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
    error {ztk::canvas} {wrong # args: should be "ztk::canvas select|selection pathName ?arg ...?"} NONE
    error {ztk::canvas select .} {"." is not a canvas} NONE

    subcommand select {
        synopsis {ztk::canvas select PATHNAME ?-tag TAG? ?-handles BOOLEAN? ?-marquee enclosed|overlapping|none? ?-command COMMAND?}
        synopsis {ztk::canvas select PATHNAME off}
        summary {Turns the tools of the selection on or off, or changes their options.}
        description {
            Puts the bind tag `ZtkCanvasSelect` after the canvas in its bind tags, so the bindings of a script on the canvas and on its items still run. Then:

            - A press of button 1 picks the top item at the pointer, with the hit test of `canvas pick`. An item that is not in the selection becomes the selection, and Shift adds it. A press with Shift on a selected item takes it away. A drag moves the selection with `canvas move`.
            - With `-handles 1` (the default), eight squares and a dashed box show the `bbox` of the selection. A drag of a square scales the selection about the opposite square with `canvas scale`, on one axis for a square in the middle of an edge. The squares are 7 window pixels at each zoom, with the tag `ztk::handle`.
            - A press on no item clears the selection, and with Shift keeps it. With `-marquee enclosed` (the default) or `overlapping`, a drag then shows a dashed rectangle, and at the release the shown items in it that are not disabled join the selection. `none` turns the marquee off.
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
        error {canvas .ed3; ztk::canvas select .ed3 -size 9} {bad option "-size": must be -command, -handles, -marquee, or -tag} NONE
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
        error {canvas .es2; ztk::canvas selection .es2 spin} {wrong # args: should be "ztk::canvas selection pathName ?clear|set ids|add ids|remove ids?"} NONE
    }
}
