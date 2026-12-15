# The reference of the command ztk::draw. The format is the format of
# ztcl (docs/dev/reference-format.md in the ztcl repository).

command ztk::draw {
    area widgets
    kind command
    since 1.0.0-beta.15
    synopsis {ztk::draw SUBCOMMAND NAME ?ARG ...?}
    summary {Makes the named pictures of the drawing API: fills and strokes of paths, rects, texts, images, states, and other pictures, that a canvas item shows.}
    description {
        A picture is a list of commands in the order of the calls: fills and strokes of paths, rects, texts, images, the states of `push` and `pop`, and other pictures. The path data is the text of the attribute `d` of SVG, with the commands `M L H V C S Q T A Z` and their relative forms. The picture keeps the triangles of each path after the first frame, and makes them again only when the pixels of one unit change by more than a factor of 2. A canvas item of the type `picture` shows a picture at a point: `.c create picture X Y -picture NAME`. Many items can show one picture, each with its own `-transform`.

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
    error {ztk::draw} {wrong # args: should be "ztk::draw create|fill|stroke|rect|text|image|push|pop|picture|clear|delete|render|svg|pdf|pdfpage|names|info ?arg ...?"} {TCL WRONGARGS}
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
        error {ztk::draw create f2; ztk::draw fill f2 {M 0 0 L 1 0 L 0 1 Z} -width 2} {bad option "-width": must be -color or -opacity} {TCL LOOKUP INDEX option -width}
        option -color {
            type {color}
            summary {Sets the color of the fill, which is black by default.}
        }
        option -opacity {
            type {number}
            summary {Sets the opacity of the fill, from 0 to 1.}
        }
    }

    subcommand stroke {
        synopsis {ztk::draw stroke NAME PATHDATA ?-color COLOR? ?-width N? ?-cap butt|round|square? ?-join miter|round|bevel? ?-miterlimit N? ?-dash LIST? ?-opacity N?}
        summary {Adds the stroke of a path.}
        description {
            `-width` is the width of the line in pixels; the default is 1. `-cap` sets the ends of an open subpath; the default is `butt`. `-join` sets the corners; the default is `miter`, with a bevel past `-miterlimit` (default 4). `-dash` is a list of lengths in pixels, at each width: on, off, on, and so on. A transform of `push` moves the path, and the width stays in pixels. A closed subpath has a join at its first point.
        }
        returns {An empty string.}
        example {
            ztk::draw create s1
            ztk::draw stroke s1 {M 0 0 Q 50 40 100 0} -color #303030 -width 3 -cap round -dash {8 4}
        } {}
        example {
            ztk::draw create s3
            ztk::draw rect s3 0 0 40 8 -color #000000
            ztk::draw stroke s3 {M 0 4 L 40 4} -color #ffffff -width 4 -dash {4 4}
            image create photo s3p
            ztk::draw render s3 s3p 40 8
            set row ""
            for {set x 0} {$x < 40} {incr x} { append row [expr {[lindex [s3p get $x 4] 0] > 128 ? "#" : "."}] }
            set row
        } {####....####....####....####....####....}
        example {
            ztk::draw create s4
            ztk::draw rect s4 0 0 80 40 -color #000000
            ztk::draw push s4 -transform {4 0 0 4 0 0}
            ztk::draw stroke s4 {M 0 5 L 20 5} -color #ffffff -width 2
            ztk::draw pop s4
            image create photo s4p
            ztk::draw render s4 s4p 80 40
            set n 0
            for {set y 0} {$y < 40} {incr y} { if {[lindex [s4p get 40 $y] 0] > 128} { incr n } }
            set n
        } {2}
        error {ztk::draw create s2; ztk::draw stroke s2 {M 0 0 L 1 1} -cap flat} {bad cap "flat": must be butt, round, or square} NONE
        option -color {
            type {color}
            summary {Sets the color of the line.}
        }
        option -width {
            type {number}
            summary {Sets the width of the line in pixels, which is 1 by default.}
        }
        option -cap {
            type {butt, round, or square}
            summary {Sets the ends of an open subpath.}
        }
        option -join {
            type {miter, round, or bevel}
            summary {Sets the corners.}
        }
        option -miterlimit {
            type {number}
            summary {Sets the limit of a miter join, which is 4 by default.}
        }
        option -dash {
            type {list}
            summary {Sets the lengths of the dashes in pixels: on, off, on, and so on.}
        }
        option -opacity {
            type {number}
            summary {Sets the opacity of the line.}
        }
    }

    subcommand rect {
        synopsis {ztk::draw rect NAME X Y WIDTH HEIGHT ?-color COLOR? ?-radius RADII? ?-smooth BOOL? ?-borderwidth N? ?-bordercolor COLOR? ?-opacity N?}
        summary {Adds a box with radii, smooth corners, and a border.}
        description {
            The renderers draw the box as one quad, as the box of a widget. `-radius` is one radius or four: top-left, top-right, bottom-right, and bottom-left; the default is 0. `-smooth 1` gives smooth corners (superellipses), as `corner-shape: squircle`. `-borderwidth` is the width of the border inside the box, in the units of the picture, and `-bordercolor` its color; the default is black. Under a turn the box is triangles with round corners.
        }
        returns {An empty string.}
        example {
            ztk::draw create r1
            ztk::draw rect r1 0 0 40 20 -color #2060c0 -radius 6 -borderwidth 1 -bordercolor black
            ztk::draw info r1
        } {commands 1 bbox {0.0 0.0 40.0 20.0}}
        error {ztk::draw create e3; ztk::draw rect e3 0 0 1 1 -radius {1 2}} {bad radius "1 2": must be 1 or 4 numbers} NONE
        error {ztk::draw create e4; ztk::draw rect e4 0 0 1} {wrong # args: should be "ztk::draw rect NAME X Y WIDTH HEIGHT ?-color COLOR? ?-radius RADII? ?-smooth BOOL? ?-borderwidth N? ?-bordercolor COLOR? ?-opacity N?"} {TCL WRONGARGS}
        option -color {
            type {color}
            summary {Sets the color of the box.}
        }
        option -radius {
            type {list}
            summary {Sets one radius or four radii of the corners.}
        }
        option -smooth {
            type {boolean}
            summary {Makes the corners smooth, as superellipses.}
        }
        option -borderwidth {
            type {number}
            summary {Sets the width of the border inside the box.}
        }
        option -bordercolor {
            type {color}
            summary {Sets the color of the border, which is black by default.}
        }
        option -opacity {
            type {number}
            summary {Sets the opacity of the box.}
        }
    }

    subcommand text {
        synopsis {ztk::draw text NAME X Y TEXT ?-font FONT? ?-color COLOR? ?-opacity N?}
        summary {Adds a line of text.}
        description {
            The left end of the base line of the text is at X Y. `-font` is a font of Tk, a named font or a description such as `{Helvetica 12 bold}`; the default is `TkDefaultFont`. The picture shapes the text at each scale. Under a turn the text turns with it, with the same scale on both axes and no mirror.
        }
        returns {An empty string.}
        example {
            ztk::draw create t1
            ztk::draw text t1 4 14 Depth -font {Helvetica 12}
            ztk::draw info t1
        } {commands 1 bbox {4.0 -2.0 50.0 18.0}}
        error {ztk::draw create e5; ztk::draw text e5 0 0 hi -size 3} {bad option "-size": must be -font, -color, or -opacity} {TCL LOOKUP INDEX option -size}
        option -font {
            type {string}
            summary {Sets the font, which is `TkDefaultFont` by default.}
        }
        option -color {
            type {color}
            summary {Sets the color of the text.}
        }
        option -opacity {
            type {number}
            summary {Sets the opacity of the text.}
        }
    }

    subcommand image {
        synopsis {ztk::draw image NAME PHOTO X Y WIDTH HEIGHT ?-opacity N? ?-nearest BOOL?}
        summary {Adds a photo stretched to a rect.}
        description {
            PHOTO is the name of a photo image, looked up at each frame; a name with no photo is left out. `-nearest 1` gives each pixel the nearest pixel of the photo, so each pixel of the photo is a sharp block; the default is the bilinear filter. A photo larger than 1022 pixels on a side draws as tiles of 126 pixels, the tiles in view only, and more than 32 of them in view leave it out. Under a turn the image is left out.
        }
        returns {An empty string.}
        example {
            image create photo ph1 -width 2 -height 2
            ztk::draw create m1
            ztk::draw image m1 ph1 0 0 16 16 -nearest 1
            ztk::draw info m1
        } {commands 1 bbox {0.0 0.0 16.0 16.0}}
        error {ztk::draw create e6; ztk::draw image e6 ph1 0 0 1 1 -filter x} {bad option "-filter": must be -opacity or -nearest} {TCL LOOKUP INDEX option -filter}
        option -opacity {
            type {number}
            summary {Sets the opacity of the image.}
        }
        option -nearest {
            type {boolean}
            summary {Gives each pixel the nearest pixel of the photo, in place of the bilinear filter.}
        }
    }

    subcommand push {
        synopsis {ztk::draw push NAME ?-transform MATRIX? ?-clip RECT? ?-opacity N?}
        summary {Starts a transform, a clip, and an opacity for the next commands.}
        description {
            The state lasts until its `pop`, and states nest. `-transform` is `a b c d e f`, as the `-transform` of a canvas item, inside the transform of the push. `-clip` is `X Y WIDTH HEIGHT` in the units at the push, before its transform; a turned clip clips to the box around it. `-opacity` multiplies the opacity of each next command, and each command blends alone, so overlapping commands show through each other.
        }
        returns {An empty string.}
        example {
            ztk::draw create u1
            ztk::draw push u1 -transform {1 0 0 1 10 10} -clip {0 0 20 20} -opacity 0.5
            ztk::draw rect u1 0 0 30 30 -color red
            ztk::draw pop u1
            ztk::draw info u1
        } {commands 3 bbox {10.0 10.0 40.0 40.0}}
        error {ztk::draw create e7; ztk::draw push e7 -transform {1 0 0}} {bad transform "1 0 0": must be a list of 6 numbers} NONE
        option -transform {
            type {list}
            summary {Sets the matrix `a b c d e f` of the state.}
        }
        option -clip {
            type {list}
            summary {Sets the clip rectangle `X Y WIDTH HEIGHT` of the state.}
        }
        option -opacity {
            type {number}
            summary {Multiplies the opacity of each next command.}
        }
    }

    subcommand pop {
        synopsis {ztk::draw pop NAME}
        summary {Ends the last state of `push`.}
        description {
            A pop with no push counts as a command and has no effect on the frame.
        }
        returns {An empty string.}
        example {
            ztk::draw create p1
            ztk::draw pop p1
            dict get [ztk::draw info p1] commands
        } {1}
        error {ztk::draw create e8; ztk::draw pop e8 x} {wrong # args: should be "ztk::draw pop NAME"} {TCL WRONGARGS}
    }

    subcommand picture {
        synopsis {ztk::draw picture NAME OTHER ?-transform MATRIX?}
        summary {Draws another picture inside the picture.}
        description {
            OTHER is the name of a picture, looked up at each frame. It keeps its own triangles, so a symbol makes them once and shows many times. `-transform` applies inside the transform of the current state. A picture inside pictures stops at 8 levels.
        }
        returns {An empty string.}
        example {
            ztk::draw create star
            ztk::draw fill star {M 0 0 L 4 0 L 2 3 Z}
            ztk::draw create row
            ztk::draw picture row star
            ztk::draw picture row star -transform {1 0 0 1 10 0}
            dict get [ztk::draw info row] commands
        } {2}
        error {ztk::draw create e9; ztk::draw picture e9 star -scale 2} {bad option "-scale": must be -transform} {TCL LOOKUP INDEX option -scale}
        option -transform {
            type {list}
            summary {Applies a matrix inside the transform of the current state.}
        }
    }

    subcommand clear {
        synopsis {ztk::draw clear NAME}
        summary {Removes each command of a picture.}
        description {
            The picture keeps its name, and each item that shows it draws no pixel until the next command.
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

    subcommand render {
        synopsis {ztk::draw render NAME PHOTO WIDTH HEIGHT ?-scale N?}
        summary {Draws a picture into a photo image.}
        description {
            Draws the picture with the CPU renderer into the photo PHOTO, which gets WIDTH by HEIGHT units (1 to 4096) with the point 0 0 of the picture at its top-left corner. A pixel where the picture draws nothing is clear. `-scale` 2 or 3 gives that many pixels for each unit, and the photo gets that density.
        }
        returns {An empty string.}
        example {
            ztk::draw create rr
            ztk::draw rect rr 0 0 4 4 -color red
            image create photo rrp
            ztk::draw render rr rrp 8 8
            list [image width rrp] [rrp get 1 1]
        } {8 {255 0 0}}
        error {ztk::draw create rr2; ztk::draw render rr2 nophoto 8 8} {image "nophoto" doesn't exist} NONE
        option -scale {
            type {integer}
            summary {Gives that many pixels for each unit.}
        }
    }

    subcommand pdf {
        since 1.0.0-beta.17
        synopsis {ztk::draw pdf NAME WIDTH HEIGHT}
        summary {Gives a picture as a PDF file of one page of vectors.}
        description {
            Gives the bytes of a PDF file with one page of WIDTH by HEIGHT units, with the point 0 0 of the picture at its top-left corner. A unit is 0.75 point, as in `canvas postscript`. A fill is a path with the even-odd rule, and a stroke keeps its width in pixels at each zoom. An arc becomes cubic curves. A text is text with an embedded subset of its TrueType font, so a reader can copy and search it. An image is the PNG of its photo. A push is a saved state with its transform and its clip, and its opacity multiplies the opacity of each command in it.

            A text in a variable font, such as the built-in font, uses the default instance of the font. A text is opaque.
        }
        returns {The bytes of the PDF file.}
        see {{ztk::draw svg} {canvas pdf}}
        example {
            ztk::draw create pf
            ztk::draw fill pf {M0 0 L4 0 L4 4 Z} -color red
            string range [ztk::draw pdf pf 10 10] 0 4
        } {%PDF-}
        error {ztk::draw create pf2; ztk::draw pdf pf2 0 10} {the size must be more than 0 and at most 200000} NONE
    }

    subcommand svg {
        synopsis {ztk::draw svg NAME WIDTH HEIGHT}
        summary {Gives a picture as an SVG document of vectors.}
        description {
            Gives an SVG document WIDTH by HEIGHT units, with the point 0 0 of the picture at its top-left corner. A fill is a path with the even-odd rule, a stroke keeps its width in pixels at each zoom, a text has its font, an image is the PNG of its photo, and a push is a group with its transform, opacity, and clip.
        }
        returns {The SVG document.}
        example {
            ztk::draw create sv
            ztk::draw fill sv {M0 0 L4 0 L4 4 Z} -color red
            string match {*<path d="M0 0 L4 0 L4 4 Z" fill="#ff0000" fill-rule="evenodd"/>*} [ztk::draw svg sv 10 10]
        } {1}
        error {ztk::draw create sv2; ztk::draw svg sv2 0 10} {the size must be more than 0} NONE
    }

    subcommand pdfpage {
        synopsis {ztk::draw pdfpage NAME DOC PAGE ?-scale S?}
        summary {Sets a picture to a page of a PDF document.}
        description {
            Sets the picture to page PAGE, from 1, of DOC, a document of `ztcl::pdf open` or `create`. The top-left corner of the crop box is at 0 0, and one point is S pixels (default 1). The picture has each fill with its rule, each stroke, each glyph as one image of the glyph atlas (the outline of a turned, skewed, stroked, or clip glyph), the clip paths of the page, the opacity of its transparency groups, each image as a photo, and each shading as bands and cells of flat color in its clip.

            A stroke keeps its width at the scale of the command, so a new scale needs the command again. A clip path clips an image only to the box of the path. The rotation of the page is not drawn yet.
        }
        returns {The width and the height of the page in pixels.}
        see {{ztk::draw render} {ztk::draw picture}}
        example {
            package require ztcl::pdf
            set doc [ztcl::pdf create]
            set page [ztcl::pdf page $doc 100 50]
            ztcl::pdf rect $doc $page 10 10 30 20 -fill {1 0 0}
            ztk::draw create pp
            ztk::draw pdfpage pp $doc 1 -scale 2
        } {200.0 100.0}
        error {package require ztcl::pdf; ztk::draw create pp2; ztk::draw pdfpage pp2 [ztcl::pdf create] 1} {the document has no page 1} {ZTCL PDF INDEX}
        option -scale {
            type {number}
            summary {Sets the count of pixels for each point.}
        }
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
        summary {Gives the count of commands and the box of a picture.}
        description {
            A dict: `commands`, the count of commands, and `bbox`, the box x0 y0 x1 y1 in the units of the picture, with half the width of each stroke: the paths, the rects, the images, and the box of each text in its font (its width, and its ascent and descent at the base line), through the transforms of the states, with no clip and no other picture. `bbox` is empty for a picture with no points.
        }
        returns {A dict.}
        example {
            ztk::draw create i1
            ztk::draw fill i1 {M 0 0 L 10 0 L 10 5 Z}
            ztk::draw info i1
        } {commands 1 bbox {0.0 0.0 10.0 5.0}}
        example {
            ztk::draw create i3
            ztk::draw stroke i3 {M 0 10 L 100 10} -width 4
            ztk::draw info i3
        } {commands 1 bbox {-2.0 8.0 102.0 12.0}}
        example {
            ztk::draw create i4
            ztk::draw fill i4 {M 0 0 L 10 0 L 10 5 Z}
            ztk::draw create i5
            ztk::draw picture i5 i4
            ztk::draw info i5
        } {commands 1 bbox {}}
        error {ztk::draw info i2} {picture "i2" does not exist} NONE
    }
}
