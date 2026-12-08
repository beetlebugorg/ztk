# The reference of the command ztk::draw. The format is the format of
# ztcl (docs/dev/reference-format.md in the ztcl repository).

command ztk::draw {
    area widgets
    kind command
    since 1.0.0-beta.15
    synopsis {ztk::draw SUBCOMMAND NAME ?ARG ...?}
    summary {Makes the named pictures of the drawing API: fills and strokes of paths that a canvas item shows.}
    description {
        A picture is a list of fills and strokes of paths, in the order of the calls. The path data is the text of the attribute `d` of SVG, with the commands `M L H V C S Q T A Z` and their relative forms. The picture keeps the triangles of each path after the first frame, and makes them again only when the pixels of one unit change by more than a factor of 2. A canvas item of the type `picture` shows a picture at a point: `.c create picture X Y -picture NAME`. Many items can show one picture, each with its own `-transform`.

        The renderers draw the triangles on the GPU, with the same pixels as the CPU renderer within 2 levels. A width of a stroke is in pixels, so a zoom of the item keeps the width of its lines. Each change of a picture paints each canvas again.
    }
    see {{canvas create}}
    example {
        ztk::draw create tri
        ztk::draw fill tri {M 0 0 L 10 0 L 5 8 Z} -color red
        ztk::draw stroke tri {M 0 0 L 10 0 L 5 8 Z} -color black -width 2 -join round
        set r [dict get [ztk::draw info tri] commands]
        ztk::draw delete tri
        set r
    } {2}
    error {ztk::draw} {wrong # args: should be "ztk::draw create|fill|stroke|clear|delete|names|info ?arg ...?"} {TCL WRONGARGS}
    error {ztk::draw fill nope {M 0 0 L 1 0 L 0 1 Z}} {picture "nope" does not exist} NONE
    error {ztk::draw create e1; ztk::draw fill e1 {L 1 1}} {bad path data "L 1 1"} NONE

    subcommand create {
        synopsis {ztk::draw create NAME}
        summary {Makes an empty picture.}
        description {
            NAME is any text that is not empty and not the name of a picture.
        }
        returns {NAME.}
        example {
            ztk::draw create c1
        } {c1}
        error {ztk::draw create c2; ztk::draw create c2} {picture "c2" already exists} NONE
    }

    subcommand fill {
        synopsis {ztk::draw fill NAME PATHDATA ?-color COLOR? ?-opacity N?}
        summary {Adds the fill of a path.}
        description {
            Each closed subpath is a ring. A ring inside an odd count of other rings is a hole: this is the even-odd rule for rings that do not cross. The fill of a ring that crosses itself covers each point one time. `-color` is a color of Tk or `#rrggbbaa`; the default is black. `-opacity` is from 0 to 1; the default is 1.
        }
        returns {An empty string.}
        example {
            ztk::draw create f1
            ztk::draw fill f1 {M 0 0 h 20 v 20 h -20 Z M 5 5 v 10 h 10 v -10 Z} -color #2060c0
        } {}
        error {ztk::draw create f2; ztk::draw fill f2 {M 0 0 L 1 0 L 0 1 Z} -width 2} {bad option "-width": must be -color or -opacity} NONE
    }

    subcommand stroke {
        synopsis {ztk::draw stroke NAME PATHDATA ?-color COLOR? ?-width N? ?-cap butt|round|square? ?-join miter|round|bevel? ?-miterlimit N? ?-dash LIST? ?-opacity N?}
        summary {Adds the stroke of a path.}
        description {
            `-width` is the width of the line in pixels; the default is 1. `-cap` sets the ends of an open subpath; the default is `butt`. `-join` sets the corners; the default is `miter`, with a bevel past `-miterlimit` (default 4). `-dash` is a list of lengths in pixels: on, off, on, and so on. A closed subpath has a join at its first point.
        }
        returns {An empty string.}
        example {
            ztk::draw create s1
            ztk::draw stroke s1 {M 0 0 Q 50 40 100 0} -color #303030 -width 3 -cap round -dash {8 4}
        } {}
        error {ztk::draw create s2; ztk::draw stroke s2 {M 0 0 L 1 1} -cap flat} {bad cap "flat": must be butt, round, or square} NONE
    }

    subcommand clear {
        synopsis {ztk::draw clear NAME}
        summary {Removes each fill and stroke of a picture.}
        description {
            The picture keeps its name, and each item that shows it draws nothing until the next fill or stroke.
        }
        returns {An empty string.}
        example {
            ztk::draw create k1
            ztk::draw fill k1 {M 0 0 L 1 0 L 0 1 Z}
            ztk::draw clear k1
            dict get [ztk::draw info k1] commands
        } {0}
        error {ztk::draw clear k2} {picture "k2" does not exist} NONE
    }

    subcommand delete {
        synopsis {ztk::draw delete NAME}
        summary {Removes a picture.}
        description {
            An item that shows the picture stays, and draws nothing until a new picture gets the name.
        }
        returns {An empty string.}
        example {
            ztk::draw create d1
            ztk::draw delete d1
            ztk::draw names
        } {}
        error {ztk::draw delete d2} {picture "d2" does not exist} NONE
    }

    subcommand names {
        synopsis {ztk::draw names}
        summary {Gives the names of the pictures, in the order of their creation.}
        description {
            A picture that `delete` removed is not in the list.
        }
        returns {A list of names.}
        example {
            ztk::draw create n1
            set r [ztk::draw names]
            ztk::draw delete n1
            set r
        } {n1}
        error {ztk::draw names x} {wrong # args: should be "ztk::draw names"} {TCL WRONGARGS}
    }

    subcommand info {
        synopsis {ztk::draw info NAME}
        summary {Gives the count of fills and strokes and the box of a picture.}
        description {
            A dict: `commands`, the count of fills and strokes, and `bbox`, the box x0 y0 x1 y1 in the units of the picture, with half the width of each stroke. `bbox` is empty for a picture with no points.
        }
        returns {A dict.}
        example {
            ztk::draw create i1
            ztk::draw fill i1 {M 0 0 L 10 0 L 10 5 Z}
            ztk::draw info i1
        } {commands 1 bbox {0.0 0.0 10.0 5.0}}
        error {ztk::draw info i2} {picture "i2" does not exist} NONE
    }
}
