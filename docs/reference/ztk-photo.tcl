# The reference of the command ztk::photo. The format is the format of
# ztcl (docs/dev/reference-format.md in the ztcl repository).

command ztk::photo {
    area widgets
    kind command
    since 1.0.0-beta.10
    synopsis {ztk::photo SUBCOMMAND ?ARG ...?}
    summary {Resizes, crops, turns, and mirrors a photo, and reads the EXIF orientation of an image file.}
    description {
        The operations of ztk on the pixels of a photo, for a thumbnail, a crop, or a photo from a phone. The photo command of Tk has none of these, so they are a command of their own and the photo command keeps the subcommands of Tk. The code is ztk's own, so each platform gives the same pixels.

        SRC and DST are names of photos, and DST can be SRC. DST gets the size of the result, with `-width` and `-height` 0, and the `-density` of SRC. A blend of pixels works on the colors times their alpha, so a clear pixel gives no dark edge.

        A photo from a phone: `set o [ztk::photo orientation $bytes]; image create photo p -data $bytes; ztk::photo orient p p $o; ztk::photo resize p thumb 200 0`. A photo that reads a file leaves its orientation alone, as in Tk.
    }
    see {{image create}}
    example {
        image create photo s -width 2 -height 1
        s put {{red blue}}
        image create photo d
        ztk::photo flip s d horizontal
        d get 0 0
    } {0 0 255}
    error {ztk::photo} {wrong # args: should be "ztk::photo subcommand ?arg ...?"} {TCL WRONGARGS}
    error {ztk::photo bogus} {unknown or ambiguous subcommand "bogus": must be crop, flip, orient, orientation, resize, or rotate} NONE
    error {ztk::photo flip nope nope horizontal} {image "nope" doesn't exist or is not a photo image} NONE -tcl 8.6
    error {ztk::photo flip nope nope horizontal} {image "nope" does not exist or is not a photo image} NONE -tcl 9.1

    subcommand resize {
        synopsis {ztk::photo resize SRC DST WIDTH HEIGHT ?-filter smooth|nearest?}
        summary {Scales a photo to a size.}
        description {
            A 0 for WIDTH or HEIGHT keeps the aspect ratio of SRC: the other side is rounded, and at least 1. `smooth`, the default, averages the area under each new pixel along a side that gets smaller, and blends the 2 nearest pixels along a side that gets larger; one side and then the other. `nearest` uses the pixel under the middle of each new pixel. The largest side is 8,192.
        }
        returns {An empty string.}
        example {
            image create photo s -width 4 -height 2
            s put {{red red blue blue} {red red blue blue}}
            image create photo t
            ztk::photo resize s t 2 0
            list [image width t] [image height t] [t get 0 0] [t get 1 0]
        } {2 1 {255 0 0} {0 0 255}}
        example {
            image create photo s2 -width 2 -height 1
            s2 put {{black white}}
            ztk::photo resize s2 s2 1 1
            s2 get 0 0
        } {128 128 128}
        error {image create photo e1 -width 2 -height 2; ztk::photo resize e1 e1 0 0} {bad size "0 0": the width and the height must be 0 or more, and one more than 0} NONE
        error {image create photo e2 -width 2 -height 2; ztk::photo resize e2 e2 4 4 -filter cubic} {bad filter "cubic": must be smooth or nearest} NONE
        error {image create photo e3 -width 2 -height 2; ztk::photo resize e3 e3 4} {wrong # args: should be "ztk::photo resize src dst width height ?-filter smooth|nearest?"} {TCL WRONGARGS}
        option -filter {
            type {smooth or nearest}
            summary {Sets the filter that makes the new pixels.}
        }
    }

    subcommand crop {
        synopsis {ztk::photo crop SRC DST X1 Y1 X2 Y2}
        summary {Cuts a region out of a photo.}
        description {
            The region from X1 Y1 to X2 Y2, the end not counted, as `-from` of `data`. The region is inside SRC.
        }
        returns {An empty string.}
        example {
            image create photo c -width 3 -height 1
            c put {{red green blue}}
            ztk::photo crop c c 1 0 3 1
            list [image width c] [c get 0 0]
        } {2 {0 128 0}}
        error {image create photo c2 -width 4 -height 2; ztk::photo crop c2 c2 0 0 5 1} {the region 0 0 5 1 is outside the image of 4 by 2} NONE
    }

    subcommand rotate {
        synopsis {ztk::photo rotate SRC DST DEGREES ?-background COLOR?}
        summary {Turns a photo anticlockwise.}
        description {
            Turns anticlockwise on the screen, as `canvas rotate`. A multiple of 90 moves the pixels exactly. Another angle gives a box that holds the whole turned image: each pixel blends the 4 pixels of SRC nearest to its middle turned back, and the corners are clear, or COLOR.
        }
        returns {An empty string.}
        example {
            image create photo r -width 2 -height 1
            r put {{red blue}}
            ztk::photo rotate r r 90
            list [image width r] [image height r] [r get 0 0]
        } {1 2 {0 0 255}}
        example {
            image create photo r2 -width 10 -height 10
            r2 put red -to 0 0 10 10
            ztk::photo rotate r2 r2 45 -background white
            list [image width r2] [r2 get 0 0]
        } {15 {255 255 255}}
        error {image create photo r3 -width 2 -height 2; ztk::photo rotate r3 r3 x} {expected floating-point number but got "x"} NONE
        option -background {
            type {color}
            summary {Sets the color of the corners, which are clear by default.}
        }
    }

    subcommand flip {
        synopsis {ztk::photo flip SRC DST horizontal|vertical}
        summary {Mirrors a photo left to right, or top to bottom.}
        description {
            `horizontal` swaps the left and the right, and `vertical` swaps the top and the bottom; the size stays.
        }
        returns {An empty string.}
        example {
            image create photo f -width 1 -height 2
            f put {{red} {blue}}
            ztk::photo flip f f vertical
            f get 0 0
        } {0 0 255}
        error {image create photo f2 -width 1 -height 1; ztk::photo flip f2 f2 up} {bad direction "up": must be horizontal or vertical} NONE
    }

    subcommand orientation {
        synopsis {ztk::photo orientation DATA}
        summary {Gives the EXIF orientation of the bytes of an image file.}
        description {
            DATA is the bytes of a JPEG file, with the orientation in its Exif segment APP1, or of a PNG file, with the orientation in its chunk `eXIf`. Gives 1 to 8, the value of the TIFF tag 274, or 1 when there is none. A script reads the file with `fconfigure $f -translation binary`, or gets the bytes from a picker.
        }
        returns {An integer from 1 to 8.}
        example {ztk::photo orientation {not an image}} 1
        error {ztk::photo orientation} {wrong # args: should be "ztk::photo orientation data"} {TCL WRONGARGS}
    }

    subcommand orient {
        synopsis {ztk::photo orient SRC DST ORIENTATION}
        summary {Turns and mirrors a photo so an image of an EXIF orientation shows upright.}
        description {
            ORIENTATION is a value of `orientation`: 1 keeps the image; 2 and 4 mirror it left to right and top to bottom; 3 turns it by 180 degrees; 6 and 8 turn it by 90 degrees clockwise and anticlockwise; 5 and 7 mirror it on a diagonal.
        }
        returns {An empty string.}
        example {
            image create photo o -width 2 -height 1
            o put {{red blue}}
            ztk::photo orient o o 6
            list [image width o] [image height o] [o get 0 0]
        } {1 2 {255 0 0}}
        error {image create photo o2 -width 1 -height 1; ztk::photo orient o2 o2 9} {bad orientation "9": must be 1 to 8} NONE
    }
}
