# The reference of the command image, its three image types, and the
# command of an image. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command image {
    area images
    kind command
    since 1.0.0-beta.1
    synopsis {image SUBCOMMAND ?ARG ...?}
    synopsis {IMAGENAME SUBCOMMAND ?ARG ...?}
    summary {Makes images, gives their size and type, and deletes them.}
    description {
        An image is a picture that a widget can show, such as in the `-image` option of a [`button`](cmd:button) or a [`label`](cmd:label). `image create` makes an image and a command with the name of the image. The subcommands of that command read and change the image.

        ztk has three types of image:

        - `photo`: a picture of RGBA pixels from image data, a file, or the colors of a script. Its command has `blank`, `cget`, `configure`, `copy`, `data`, `get`, `put`, `read`, `redither`, `transparency`, and `write`.
        - `bitmap`: a picture of two colors from the data of an XBM file. Its command has `cget` and `configure`.
        - `icon`: a vector picture of SVG path data, drawn in the color of the text of the widget that shows it. Its command has `cget` and `configure`.

        A photo reads the formats PNG, GIF (the frame of `-format {gif -index N}`, the first by default, on the logical screen of the file), PPM, JPEG, WebP, and SVG. The format comes from the first bytes of the data. The web build has no decoder of its own for JPEG and WebP: it gives the bytes to the decoder of the browser, and AVIF also. The script waits while the browser decodes, so `image create` gives the image at once, as in the native build. This needs the JavaScript Promise Integration (JSPI) of the browser and a script that runs in the frames or in `evalAsync` of the page. In a synchronous `eval` of the page, or in a browser with no JSPI, the result is the error of data that no decoder reads. The images of an app bundle (`ztk bundle --target wasm`) are the exception: the page decodes them before the script starts, up to 64 MiB of pixels in all, so they load in each call and in each browser. HEIF images need the decoder of the system on macOS, iOS, Android, and Windows, or a build with `-Dheif`.

        A widget that shows an image draws again when the pixels change. The sizes of an image are in logical pixels.
    }
    difference {`redither` does nothing: ztk draws a photo in full color, with no dither.}
    difference {The PNG that `data` and `write` give has no `sBIT` or `tEXt` chunk, so its bytes differ from the PNG of Tk with the same pixels. The PPM and the GIF have the bytes of Tk 8.6.}
    difference {`image inuse` gives 0, also when a widget shows the image. Tk 8.6.16 gives 1 for an image that a widget shows.}
    difference {`-density` and the SVG options of `-format` are part of ztk. Tk 8.6.16 has no `-density` and no SVG format.}
    difference {The type `icon` is part of ztk. Tk 8.6.16 has no vector image.}
    difference {The errors have the `-errorcode` `NONE`, except some wrong counts of arguments. Tk 8.6.16 gives codes such as `TK LOOKUP IMAGE` and `TK IMAGE PHOTO BAD_OPTION`.}
    see {{image create} {image put} {image get} button label}
    example {
        image create photo dot -width 2 -height 2
        dot put red -to 0 0 2 2
        dot get 1 1
    } {255 0 0}
    example {
        image create photo icon -width 16 -height 16
        button .b -image icon
        .b cget -image
    } icon
    error {image} {wrong # args: should be "image option ?args?"} {TCL WRONGARGS}
    error {image copy a b} {bad option "copy": must be create, delete, height, inuse, names, type, types, or width} {TCL LOOKUP INDEX option copy}

    subcommand create {
        synopsis {image create photo ?NAME? ?-option VALUE ...?}
        synopsis {image create bitmap ?NAME? ?-option VALUE ...?}
        synopsis {image create icon ?NAME? ?-option VALUE ...?}
        summary {Makes a photo, a bitmap, or an icon image and its command.}
        description {
            Makes an image of the type with the options, and a command with the name NAME. With no NAME, the name is `image1`, `image2`, and so on. An image with the name of an image that exists replaces it. The name of the command of the main window is an error, as in Tk, also after a `rename` of `.`.

            A photo with no `-data`, `-file`, `-width`, or `-height` is empty, 0 by 0 pixels, until `put` or `read` fills it. A photo has the options `-data`, `-file`, `-format`, `-width`, `-height`, `-density`, `-gamma`, and `-palette`. A bitmap has `-data`, `-file`, `-foreground`, `-background`, `-maskdata`, and `-maskfile`.

            An icon has `-data`, `-size`, `-stroke`, `-viewbox`, and `-foreground`. It is a template, as an icon of macOS: a label, a button, a check or radio button, a row of a `ttk::treeview`, or an image of a text widget draws its path in the color of its own text. So one icon follows the light and the dark scheme, a disabled widget, and the color of a hover. It is sharp at each scale of the screen, as the triangles of the path are made for the scale. Its pixels are clear, so a command that reads pixels, such as `wm iconphoto`, sees a clear image of its size, and a canvas draws an icon as clear pixels: use an item `picture` of [`ztk::draw`](cmd:ztk::draw) there. A menu entry does not draw images yet.
        }
        returns {The name of the image.}
        see {{image delete} {image configure}}
        example {image create photo logo} logo
        example {
            image create photo
        } image1
        example {
            image create photo pic -width 40 -height 30
            list [image width pic] [image height pic]
        } {40 30}
        error {image create vector} {image type "vector" doesn't exist} {TK LOOKUP IMAGE_TYPE vector} -tcl 8.6
        error {image create vector} {image type "vector" does not exist} {TK LOOKUP IMAGE_TYPE vector} -tcl 9.1
        error {image create} {wrong # args: should be "image create type ?name? ?-option value ...?"} {TCL WRONGARGS}
        error {image create photo p -size 3} {unknown option "-size"} NONE
        option -data {
            value DATA
            type string
            summary {The data of the image: for a photo, base64 text or the bytes of a file; for a bitmap, the text of an XBM file; for an icon, SVG path data.}
            description {
                A photo decodes the base64 text, or the bytes as a binary string, as in Tk 8.6. The format comes from the first bytes. `cget -data` gives the text of the option.

                A bitmap reads the text of an XBM file: the `#define` lines of the width and the height, and the bytes of the bits. A set bit has the foreground color.

                An icon reads the text of the attribute `d` of an SVG path, in the units of `-viewbox`: the commands `M L H V C S Q T A Z` and their relative forms. The path of most icon sets fits: copy the `d` of each path, and join several paths with a space.
            }
            example {
                set png iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==
                image create photo one -data $png
                list [image width one] [one get 0 0]
            } {1 {255 0 0}}
            example {
                image create bitmap check -data "#define c_width 3\n#define c_height 2\nstatic char c_bits\[\] = {0x05, 0x02};"
                list [image width check] [image height check]
            } {3 2}
            error {image create photo bad -data notanimage} {couldn't recognize image data} NONE -tcl 8.6
            error {image create photo bad -data notanimage} {invalid color name "notanimage"} NONE -tcl 9.1
            error {image create bitmap bad2 -data junk} {format error in bitmap data} NONE
            example {
                image create icon back -data "M19 12H5M12 19l-7-7 7-7" -stroke 2
                list [image type back] [image width back]
            } {icon 16}
            error {image create icon bad3 -data "M x"} {bad path data "M x"} NONE
        }
        option -file {
            value FILENAME
            type path
            summary {The file of the image data.}
            description {
                The file opens through the file commands of the script, so it needs the file capability, and in the jail of a root folder the path is from the root. A photo reads the formats of the command. A bitmap reads an XBM file.
            }
            example {
                set png iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==
                set f [open red.png wb]
                puts -nonewline $f [binary decode base64 $png]
                close $f
                image create photo fromfile -file red.png
                file delete red.png
                image width fromfile
            } 1
            error {image create photo nofile -file /nonexistent/a.png} {couldn't open "/nonexistent/a.png": no such file or directory} {POSIX ENOENT {no such file or directory}}
        }
        option -format {
            value FORMAT
            type list
            summary {The format of the data, and the options of an SVG image.}
            description {
                The decoder finds the format from the data, so a name of a format has no effect. For an SVG image, the list `svg` with options sets the size: `-scale S` multiplies the size of the SVG, `-scaletowidth W` and `-scaletoheight H` set one side and keep the shape, and `-dpi D` is accepted.
            }
            example {
                image create photo vec -format {svg -scale 2} -data {<svg xmlns="http://www.w3.org/2000/svg" width="10" height="5"/>}
                list [image width vec] [image height vec]
            } {20 10}
            example {
                image create photo vec2 -format {svg -scaletowidth 40} -data {<svg xmlns="http://www.w3.org/2000/svg" width="10" height="5"/>}
                list [image width vec2] [image height vec2]
            } {40 20}
            error {image create photo vec3 -format {svg -scale 0}} {-scale value must be positive} NONE
            error {image create photo vec4 -format {svg -size 2}} {bad option "-size": must be -dpi, -scale, -scaletoheight, or -scaletowidth} {TCL LOOKUP INDEX option -size}
        }
        option -width {
            value PIXELS
            type integer
            default 0
            summary {The width of a photo in pixels, or 0 for the width of its data.}
            description {
                A width above 0 fixes the width: data that is wider is cut, and a `put` outside the width does not make the photo wider. The largest width is 8,192. While the other side of the size is 0, the photo has no pixels, as in Tk 8.6; a `put` then gives it the height of its data.
            }
            example {
                image create photo wide -width 64
                set before [list [image width wide] [image height wide]]
                wide put red -to 0 0 1 1
                list $before [image width wide] [image height wide]
            } {{0 0} 64 1}
            error {image create photo w2 -width x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
            error {image create photo w2 -width x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
        }
        option -height {
            value PIXELS
            type integer
            default 0
            summary {The height of a photo in pixels, or 0 for the height of its data.}
            description {
                A height above 0 fixes the height, as `-width` does for the width. The largest height is 8,192.
            }
            example {
                image create photo tall -width 10 -height 48
                image height tall
            } 48
            error {image create photo h2 -height x} {expected integer but got "x"} {TCL VALUE INTEGER} -tcl 8.6
            error {image create photo h2 -height x} {expected integer but got "x"} {TCL VALUE NUMBER} -tcl 9.1
        }
        option -density {
            value N
            type integer
            default 1
            summary {The count of pixels of the data for each logical pixel, from 1 to 4.}
            description {
                An image for a screen with a high density has 2 or 3 pixels for each logical pixel. With `-density 2`, a photo of 64 by 64 pixels has the size 32 by 32 in the layout, and the screen shows each pixel of the data. The screen shows at most 2,097,152 pixels of one photo at a time, such as a view of 1920 by 1080 on a larger photo. A view that is much longer than wide has room for a little less. With more in view, it shows the photo at a half of its resolution, or less, and a warning goes to the error output. This option is part of ztk and is not in Tk.
            }
            example {
                image create photo sharp -density 2 -width 64 -height 64
                list [image width sharp] [image height sharp]
            } {32 32}
            error {image create photo d2 -density 5} {bad density "5": must be 1 to 4} NONE
        }
        option -gamma {
            value VALUE
            type double
            default 1.0
            summary {The gamma correction of a photo in Tk, stored with no effect.}
            description {
                ztk keeps the number for `cget` and draws the pixels as they are.
            }
            example {
                image create photo g -gamma 2.2
                g cget -gamma
            } 2.2
            error {image create photo g2 -gamma x} {expected floating-point number but got "x"} NONE
        }
        option -palette {
            value PALETTE
            type string
            summary {The palette of colors for a display with few colors, stored with no effect.}
            description {
                ztk keeps the text for `cget` and draws the pixels in full color.
            }
            example {
                image create photo pal -palette 8
                pal cget -palette
            } 8
            noerrors {ztk accepts any value.}
        }
        option -foreground {
            value COLOR
            type color
            summary {The color of the set bits of a bitmap, or of an icon.}
            description {
                The default of a bitmap is `#000000`, as in Tk. A color that is not valid is no error of `configure`: as in Tk, the bitmap shows nothing, and each widget or item that shows it gives the error in the background (`bgerror`). The default of an icon is an empty string: the icon then has the color of the text of the widget that draws it. An icon with a color keeps it in each widget and each scheme, as a mark of a state.
            }
            example {
                image create bitmap fg -foreground red
                fg cget -foreground
            } red
            error {image create bitmap fg2 -foreground} {value for "-foreground" missing} {TK VALUE_MISSING}
        }
        option -size {
            value PIXELS
            type integer
            summary {The width and the height of an icon, in logical pixels.}
            description {
                From 1 to 1024. The default is 16. The path of `-viewbox` is scaled to this size, so one path gives an icon of each size.
            }
            example {
                image create icon big -data "M4 4h16v16H4z" -size 24
                image width big
            } 24
            error {image create icon big2 -size 0} {bad size "0": must be 1 to 1024} NONE
        }
        option -stroke {
            value WIDTH
            type number
            summary {The width of the line of an icon, in units of the viewbox, or 0 for a fill.}
            description {
                With 0, the default, the path of the icon is filled, a ring inside an odd count of other rings being a hole. With a width, the path is stroked with round caps and round joins, as the outline icons of most sets are: 2 for a set on a grid of 24. The width grows with `-size`.
            }
            example {
                image create icon line -data "M4 12h16" -stroke 2
                line cget -stroke
            } 2.0
            error {image create icon line2 -stroke -1} {bad stroke "-1": must be 0 or more} NONE
        }
        option -viewbox {
            value {X Y WIDTH HEIGHT}
            type list
            summary {The rect of the path units that fills an icon.}
            description {
                The default is `0 0 24 24`. An icon of a set on another grid, such as 16 or 20 units, gives that grid here. The larger side fills `-size`.
            }
            example {
                image create icon small -data "M2 8h12" -stroke 1.5 -viewbox {0 0 16 16}
                small cget -viewbox
            } {0.0 0.0 16.0 16.0}
            error {image create icon vb -viewbox {0 0 24}} {bad viewbox "0 0 24": must be x y width height} NONE
        }
        option -background {
            value COLOR
            type color
            summary {The color of the bits that are not set, or an empty string for no color.}
            description {
                With no background, the bits that are not set show what is under the image.
            }
            example {
                image create bitmap bg -background yellow
                bg cget -background
            } yellow
            error {image create bitmap bg2 -background} {value for "-background" missing} {TK VALUE_MISSING}
        }
        option -maskdata {
            value DATA
            type string
            summary {The text of an XBM file whose set bits mark the bits of the bitmap to draw.}
            description {
                A bit that is not set in the mask is not drawn, also with a background. The mask must have the size of the bitmap.
            }
            example {
                set xbm "#define m_width 2\n#define m_height 1\nstatic char m_bits\[\] = {0x01};"
                image create bitmap masked -data $xbm -maskdata $xbm
                image width masked
            } 2
            error {
                image create bitmap mm -data "#define a_width 2\n#define a_height 1\nstatic char a_bits\[\] = {0x01};" -maskdata "#define b_width 1\n#define b_height 1\nstatic char b_bits\[\] = {0x01};"
            } {bitmap and mask have different sizes} NONE
        }
        option -maskfile {
            value FILENAME
            type path
            summary {The XBM file of the mask of a bitmap.}
            description {
                The same as `-maskdata`, with the text from a file.
            }
            example {
                image create bitmap mf
                mf cget -maskfile
            } {}
            error {image create bitmap mf2 -maskfile /nonexistent/m.xbm} {can't have mask without bitmap} NONE -tcl 8.6
            error {image create bitmap mf2 -maskfile /nonexistent/m.xbm} {cannot have a mask without a bitmap} NONE -tcl 9.1
            error {image create bitmap mf3 -file /nonexistent/m.xbm} {couldn't read bitmap file "/nonexistent/m.xbm": no such file or directory} NONE
        }
    }

    subcommand delete {
        synopsis {image delete ?NAME ...?}
        summary {Deletes images and their commands.}
        description {
            Deletes each image NAME and its command. A widget that shows the image keeps the name in its option. With no NAME, the command deletes no image.
        }
        returns {An empty string.}
        see {{image create}}
        example {
            image create photo gone
            image delete gone
            info commands gone
        } {}
        error {image delete nope} {image "nope" doesn't exist} {TK LOOKUP IMAGE nope} -tcl 8.6
        error {image delete nope} {image "nope" does not exist} {TK LOOKUP IMAGE nope} -tcl 9.1
    }

    subcommand width {
        synopsis {image width NAME}
        summary {Gives the width of an image in logical pixels.}
        description {
            A photo with `-density` gives the width of its data divided by the density.
        }
        returns {A count of pixels.}
        see {{image height}}
        example {
            image create photo w -width 20 -height 10
            image width w
        } 20
        error {image width nope} {image "nope" doesn't exist} {TK LOOKUP IMAGE nope} -tcl 8.6
        error {image width nope} {image "nope" does not exist} {TK LOOKUP IMAGE nope} -tcl 9.1
        error {image width} {wrong # args: should be "image width name"} {TCL WRONGARGS}
    }

    subcommand height {
        synopsis {image height NAME}
        summary {Gives the height of an image in logical pixels.}
        description {
            A photo with `-density` gives the height of its data divided by the density.
        }
        returns {A count of pixels.}
        see {{image width}}
        example {
            image create photo h -width 20 -height 10
            image height h
        } 10
        error {image height nope} {image "nope" doesn't exist} {TK LOOKUP IMAGE nope} -tcl 8.6
        error {image height nope} {image "nope" does not exist} {TK LOOKUP IMAGE nope} -tcl 9.1
    }

    subcommand type {
        synopsis {image type NAME}
        summary {Gives the type of an image: `photo`, `bitmap`, or `icon`.}
        description {
            Gives the type of `image create` for the image.
        }
        returns {`photo`, `bitmap`, or `icon`.}
        see {{image types}}
        example {
            image create bitmap b
            image type b
        } bitmap
        error {image type nope} {image "nope" doesn't exist} {TK LOOKUP IMAGE nope} -tcl 8.6
        error {image type nope} {image "nope" does not exist} {TK LOOKUP IMAGE nope} -tcl 9.1
    }

    subcommand types {
        synopsis {image types}
        summary {Gives the types of image.}
        description {
            Gives the types of `image create`.
        }
        returns {The list `photo bitmap icon`, in the order of wish with `icon` of ztk last.}
        see {{image create}}
        example {image types} {photo bitmap icon}
        error {image types x} {wrong # args: should be "image types"} {TCL WRONGARGS}
    }

    subcommand names {
        synopsis {image names}
        summary {Gives the names of the images.}
        description {
            Gives the name of each image, in the order of creation. The list has the icons of Tk dialogs too: `::tk::icons::error`, `::tk::icons::information`, `::tk::icons::question`, and `::tk::icons::warning`. ztk draws each one the first time a script names it or lists the images.
        }
        returns {A list of image names.}
        see {{image create}}
        example {
            image create photo n1
            image create photo n2
            lsearch -all -inline -not [image names] ::tk::icons::*
        } {n1 n2}
        error {image names x} {wrong # args: should be "image names"} {TCL WRONGARGS}
    }

    subcommand inuse {
        synopsis {image inuse NAME}
        summary {Tells if a widget or a canvas item shows the image.}
        description {
            Gives 1 when an option of a widget whose name ends in `image`, such as `-image` of a button or `-selectimage` of a checkbutton, has NAME as its value, or when an image item of a canvas has NAME as `-image`, and else 0.
        }
        returns {1 or 0.}
        see {{image delete}}
        example {
            image create photo u
            label .l -image u
            image inuse u
        } 1
        error {image inuse nope} {image "nope" doesn't exist} {TK LOOKUP IMAGE nope} -tcl 8.6
        error {image inuse nope} {image "nope" does not exist} {TK LOOKUP IMAGE nope} -tcl 9.1
    }

    subcommand put {
        synopsis {IMAGENAME put COLORS ?-to X Y?}
        synopsis {IMAGENAME put COLOR -to X1 Y1 ?X2 Y2?}
        synopsis {IMAGENAME put DATA ?-format FORMAT? ?-to X Y?}
        summary {A command of a photo: puts colors or image data into the photo.}
        description {
            COLORS is a list of rows, and each row is a list of colors. The first color goes at X Y, 0 0 by default. One COLOR with `-to X1 Y1 X2 Y2` fills the rectangle from X1 Y1 to X2 Y2. The column X2 and the row Y2 are outside the rectangle. With only X1 Y1, the color fills one pixel.

            A value that is not a list of colors is image data, as for `-data`, and it goes at X Y. A photo with no `-width` or `-height` grows to hold the new pixels.
        }
        returns {An empty string.}
        see {{image get} {image read}}
        example {
            image create photo p -width 3 -height 2
            p put {{red green blue} {white black yellow}}
            p get 2 0
        } {0 0 255}
        example {
            image create photo p2
            p2 put #ff00ff -to 0 0 4 2
            list [image width p2] [image height p2] [p2 get 3 1]
        } {4 2 {255 0 255}}
        error {image create photo p3; p3 put red -at 0 0} {unrecognized option "-at": must be -format, or -to} NONE -tcl 8.6
        error {image create photo p3; p3 put red -at 0 0} {unrecognized option "-at": must be -format, -metadata, or -to} NONE -tcl 9.1
        error {image create photo p4; p4 put {{red nocolor}}} {can't parse color "nocolor"} NONE -tcl 8.6
        error {image create photo p4; p4 put {{red nocolor}}} {invalid color name "nocolor"} NONE -tcl 9.1
        error {image create photo p5; p5 put} {wrong # args: should be "p5 put data ?-option value ...?"} {TCL WRONGARGS}
        option -to {
            type {list}
            summary {Sets the place of the pixels, or the rectangle to fill.}
        }
        option -format {
            type {string}
            summary {Sets the format of the image data.}
        }
    }

    subcommand get {
        synopsis {IMAGENAME get X Y}
        summary {A command of a photo: gives the color of one pixel.}
        description {
            Gives the red, the green, and the blue of the pixel at X Y, each from 0 to 255. The pixel 0 0 is at the top left. A pixel with no color gives `0 0 0`.
        }
        returns {A list of three integers.}
        see {{image put}}
        example {
            image create photo g -width 2 -height 2
            g put #123456 -to 1 1
            g get 1 1
        } {18 52 86}
        error {image create photo g2 -width 2 -height 2; g2 get 5 5} {g2 get: coordinates out of range} NONE
        error {image create photo g3; g3 get 0} {wrong # args: should be "g3 get x y"} {TCL WRONGARGS} -tcl 8.6
        error {image create photo g3; g3 get 0} {wrong # args: should be "g3 get x y ?-withalpha?"} {TCL WRONGARGS} -tcl 9.1
    }

    subcommand data {
        since 1.0.0-beta.10
        synopsis {IMAGENAME data ?-background COLOR? ?-format FORMAT? ?-from X1 Y1 ?X2 Y2?? ?-grayscale?}
        summary {A command of a photo: gives its pixels as colors or in a format.}
        description {
            With no `-format`, gives a list of rows, each a text of colors as `#rrggbb`. With `-format ppm`, `-format png`, or `-format gif`, gives the bytes of that format. The text of `-format` starts with the name of the format, in any case, and the rest is ignored: `gif89a` names GIF.

            A GIF has a table of up to 256 colors, in the order of their first pixel, and a region with more gives the error `too many colors`. Index 0 of the table is for the pixels with an alpha of 0, and a pixel with some alpha keeps its color, unless the result has no alpha left (see below).

            `-from` gives the region: from X1 Y1 to the edges, or to X2 Y2 with the end not counted. A missing Y is the X of its corner, as in Tk 8.6. `-background` puts each pixel on COLOR by its alpha, and `-grayscale` turns each color to a gray, with the pixel and COLOR gray before the blend. As in Tk 8.6, the region decides which of the two apply: a region with a pixel of alpha below 255 gets the background and the gray, and a region with none gets only the gray; a region of one column gets the gray only when it has such a pixel and no `-background`, and gets neither option when both are given. A GIF of a region with no alpha left, from the background or from the gray of a region with no alpha, has no index for clear pixels. An option name can be the start of one name.
        }
        returns {A list of rows of colors, or the bytes of the format.}
        see {{image write} {image get} {image put}}
        example {
            image create photo d -width 3 -height 2
            d put {{#ff0000 #00ff00 #0000ff} {#808080 #ffffff #000000}}
            d data -from 1 0
        } {{#00ff00 #0000ff} {#ffffff #000000}}
        example {
            image create photo d2 -width 2 -height 1
            d2 put {{#ff0000 #0000ff}}
            list [d2 data -grayscale] [binary encode hex [d2 data -format ppm]]
        } {{{#585858 #282828}} 50360a3220310a3235350aff00000000ff}
        error {image create photo d3 -width 2 -height 2; d3 data -from 0 0 5 5} {coordinates for -from option extend outside image} NONE
        example {
            image create photo d5 -width 2 -height 1
            d5 put {{#ff0000 #0000ff}}
            binary encode hex [d5 data -format gif]
        } {47494638396102000100910000d9d9d9ff00000000ffffffff21f90401000000002c00000000020001000002028c0a003b}
        error {image create photo d4; d4 data -format bmp} {image string format "bmp" is unknown} NONE
        option -background {
            type {color}
            summary {Sets the color that shows through a pixel with some alpha.}
        }
        option -format {
            type {string}
            summary {Sets the format of the bytes: `ppm`, `png`, or `gif`.}
        }
        option -from {
            type {list}
            summary {Sets the region to give.}
        }
        option -grayscale {
            type {flag}
            summary {Gives the pixels as shades of gray.}
        }
    }

    subcommand write {
        since 1.0.0-beta.10
        synopsis {IMAGENAME write FILENAME ?-background COLOR? ?-format FORMAT? ?-from X1 Y1 ?X2 Y2?? ?-grayscale?}
        summary {A command of a photo: writes its pixels to a file.}
        description {
            Writes the bytes that `data` gives for the same options, in the format of `-format`: PNG, GIF, or PPM. With no `-format`, the extension of the file name chooses it, as in Tk: `a.png` is PNG, and a name with no extension of a format is PPM. The file opens through the file commands of the script, as for `read`.
        }
        returns {An empty string.}
        see {{image data} {image read}}
        example {
            image create photo w -width 2 -height 1
            w put {{#ff0000 #0000ff}}
            w write w.png -format png
            image create photo w2 -file w.png
            file delete w.png
            w2 data
        } {{#ff0000 #0000ff}}
        error {image create photo w3; w3 write} {wrong # args: should be "w3 write fileName ?-option value ...?"} {TCL WRONGARGS}
        error {image create photo w4; w4 write a.bmp -format bmp} {image file format "bmp" is unknown} NONE
        option -background {
            type {color}
            summary {Sets the color that shows through a pixel with some alpha.}
        }
        option -format {
            type {string}
            summary {Sets the format of the file: PNG, GIF, or PPM.}
        }
        option -from {
            type {list}
            summary {Sets the region to write.}
        }
        option -grayscale {
            type {flag}
            summary {Writes the pixels as shades of gray.}
        }
    }

    subcommand blank {
        synopsis {IMAGENAME blank}
        summary {A command of a photo: makes each pixel transparent.}
        description {
            Each pixel gets no color, and the size stays.
        }
        returns {An empty string.}
        see {{image put}}
        example {
            image create photo bl -width 2 -height 2
            bl put red -to 0 0 2 2
            bl blank
            list [bl get 0 0] [image width bl]
        } {{0 0 0} 2}
        error {image create photo bl2; bl2 blank x} {wrong # args: should be "bl2 blank"} {TCL WRONGARGS}
    }
    subcommand transparency {
        since 1.0.0-beta.17
        synopsis {IMAGENAME transparency get X Y}
        synopsis {IMAGENAME transparency set X Y BOOLEAN}
        summary {A command of a photo: gives or sets whether a pixel is transparent.}
        description {
            `get` gives 1 when the pixel at X Y has no opacity, else 0. `set` makes the pixel transparent for a true BOOLEAN, and opaque for a false one; its color stays.
        }
        returns {1 or 0 for `get`, an empty string for `set`.}
        see {{image blank} {image get}}
        example {
            image create photo tr
            tr put white -to 0 0 2 2
            tr transparency set 1 0 true
            list [tr transparency get 0 0] [tr transparency get 1 0]
        } {0 1}
        error {image create photo tr2; tr2 transparency get 0 0} {tr2 transparency get: coordinates out of range} NONE
        error {image create photo tr3; tr3 transparency set 0 0} {wrong # args: should be "tr3 transparency set x y boolean"} {TCL WRONGARGS} -tcl 8.6
        error {image create photo tr3; tr3 transparency set 0 0} {wrong # args: should be "tr3 transparency set x y newVal ?-option?"} {TCL WRONGARGS} -tcl 9.1
    }
    subcommand redither {
        since 1.0.0-beta.17
        synopsis {IMAGENAME redither}
        summary {A command of a photo: does nothing in ztk.}
        description {
            Tk makes the dither of a photo again for a display with few colors. ztk draws each photo in full color, so the command has no effect.
        }
        returns {An empty string.}
        example {
            image create photo rd -width 1 -height 1
            rd redither
        } {}
        error {image create photo rd2; rd2 redither x} {wrong # args: should be "rd2 redither"} {TCL WRONGARGS}
    }

    subcommand copy {
        synopsis {IMAGENAME copy SOURCE ?-from X1 Y1 ?X2 Y2?? ?-to X1 Y1 ?X2 Y2?? ?-zoom X ?Y?? ?-subsample X ?Y?? ?-shrink? ?-compositingrule overlay|set?}
        summary {A command of a photo: copies a region of another photo, or of the same photo, into the photo.}
        description {
            Copies the region `-from` of SOURCE, the whole photo by default, to `-to`, 0 0 by default. `-from X1 Y1` alone goes to the bottom-right corner of SOURCE. One value is `X1 X1`, and three values are `X1 Y1 X2 X2`. `-subsample` copies every Nth pixel, and a negative value reads that axis from its far edge. `-zoom` repeats each pixel. A region of `-to` with X2 Y2 that is larger than the copy repeats the copy. The photo grows to hold the copy, unless the script set its `-width` or `-height`. A side grows to 8192 pixels, or to the side of SOURCE when that is more, and a copy that needs more is an error. `-shrink` gives the photo the size X2 Y2 of the region. `overlay`, the default, blends a pixel of SOURCE over the photo by its alpha, and `set` replaces the pixel, alpha included. An empty region copies no pixel.
        }
        returns {An empty string.}
        see {{image put} {image create}}
        example {
            image create photo cs -width 2 -height 1
            cs put {{#ff0000 #0000ff}}
            image create photo cz
            cz copy cs -zoom 2
            list [image width cz] [image height cz] [cz get 1 0] [cz get 2 1]
        } {4 2 {255 0 0} {0 0 255}}
        error {image create photo c1; c1 copy} {wrong # args: should be "c1 copy source-image ?-compositingrule rule? ?-from x1 y1 x2 y2? ?-to x1 y1 x2 y2? ?-zoom x y? ?-subsample x y?"} {TCL WRONGARGS}
        error {image create photo c2; c2 copy nope} {image "nope" doesn't exist or is not a photo image} NONE -tcl 8.6
        error {image create photo c2; c2 copy nope} {image "nope" does not exist or is not a photo image} NONE -tcl 9.1
        error {image create photo c3 -width 2 -height 2; image create photo c4; c4 copy c3 -from 0 0 3 3} {coordinates for -from option extend outside source image} NONE
        error {image create photo c5; image create photo c6; c6 copy c5 -zoom 0} {value(s) for the -zoom option must be positive} NONE
        error {image create photo c7; image create photo c8; c8 copy c7 -bogus} {unrecognized option "-bogus": must be -compositingrule, -from, -shrink, -subsample, -to, or -zoom} NONE
        option -from {
            type {list}
            summary {Sets the region of SOURCE to copy.}
        }
        option -to {
            type {list}
            summary {Sets the place in the photo for the copy.}
        }
        option -zoom {
            type {list}
            summary {Repeats each pixel of the copy that many times.}
        }
        option -subsample {
            type {list}
            summary {Copies every Nth pixel.}
        }
        option -shrink {
            type {flag}
            summary {Gives the photo the size of the copy.}
        }
        option -compositingrule {
            type {overlay or set}
            summary {Sets how the copy joins the pixels that are there.}
        }
    }

    subcommand read {
        synopsis {IMAGENAME read FILENAME ?-format FORMAT? ?-from X1 Y1 ?X2 Y2?? ?-to X Y? ?-shrink?}
        summary {A command of a photo: reads an image file into the photo.}
        description {
            Decodes the file and puts the part `-from X1 Y1 X2 Y2` of its pixels, all of them by default, at X Y, 0 0 by default. A photo with no `-width` or `-height` grows to hold them, and with `-shrink` it takes the size of X Y plus the part. A part outside the image of the file is an error. The file opens through the file commands of the script, as for `-file`. The decoder finds the format from the data; a `-format` that names no format of ztk is an error.
        }
        returns {An empty string.}
        see {{image put} {image create}}
        example {
            set png iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==
            set f [open dot.png wb]
            puts -nonewline $f [binary decode base64 $png]
            close $f
            image create photo r
            r read dot.png -to 2 1
            file delete dot.png
            list [image width r] [image height r] [r get 2 1]
        } {3 2 {255 0 0}}
        error {image create photo r2; r2 read /nonexistent/a.png} {couldn't open "/nonexistent/a.png": no such file or directory} {POSIX ENOENT {no such file or directory}}
        error {image create photo r3; r3 read a.png -zoom 2} {unrecognized option "-zoom": must be -format, -from, -shrink, or -to} NONE -tcl 8.6
        error {image create photo r3; r3 read a.png -zoom 2} {unrecognized option "-zoom": must be -format, -from, -metadata, -shrink, or -to} NONE -tcl 9.1
        error {image create photo r4; r4 read} {wrong # args: should be "r4 read fileName ?-option value ...?"} {TCL WRONGARGS}
        option -format {
            type {string}
            summary {Sets the format of the file.}
        }
        option -from {
            type {list}
            summary {Sets the part of the pixels of the file to read.}
        }
        option -to {
            type {list}
            summary {Sets the place of the pixels in the photo.}
        }
        option -shrink {
            type {flag}
            summary {Gives the photo the size of X Y plus the part.}
        }
    }

    subcommand cget {
        synopsis {IMAGENAME cget OPTION}
        summary {A command of a photo, a bitmap, or an icon: gives the value of an option.}
        description {
            Gives the value of an option of `image create` for the type of the image.
        }
        returns {The value of the option.}
        see {{image configure}}
        example {
            image create photo c -width 8
            c cget -width
        } 8
        example {
            image create bitmap cb -foreground blue
            cb cget -foreground
        } blue
        error {image create photo c2; c2 cget -size} {unknown option "-size"} NONE
        error {image create photo c3; c3 cget} {wrong # args: should be "c3 cget option"} {TCL WRONGARGS}
    }

    subcommand configure {
        synopsis {IMAGENAME configure ?OPTION? ?VALUE OPTION VALUE ...?}
        summary {A command of a photo, a bitmap, or an icon: gives or sets the options of the image.}
        description {
            With one OPTION, gives its entry: the option, two empty strings, the default, and the value. With pairs of options and values, sets them, and a widget that shows the image draws again. With no option, a bitmap and an icon give an entry for each option.
        }
        returns {An entry, a list of entries, or an empty string.}
        difference {A photo with no option gives an empty string. Tk 8.6.16 gives an entry for each option.}
        difference {The entry of a photo has an empty default, such as `{-width {} {} {} 5}`. Tk 8.6.16 gives `{-width {} {} 0 5}`.}
        difference {A bitmap with one OPTION gives the error `value for "-foreground" missing`. Tk 8.6.16 gives the entry of the option.}
        see {{image cget}}
        example {
            image create photo cf
            cf configure -width 5 -height 2
            list [image width cf] [cf configure -width]
        } {5 {-width {} {} 0 5}}
        example {
            image create bitmap cfb -foreground red
            llength [cfb configure]
        } 6
        error {image create photo cf2; cf2 configure -size 1} {unknown option "-size"} NONE
    }
}
