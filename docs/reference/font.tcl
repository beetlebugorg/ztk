# The reference of the command font. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command font {
    area styles
    kind command
    since 1.0.0-beta.1
    synopsis {font SUBCOMMAND ?ARG ...?}
    summary {Makes named fonts, changes them, and measures text in a font.}
    description {
        A font is a font description or the name of a named font. A description is a list: a family, a size, and style words, such as `{Helvetica 12 bold}`. It can also be a list of options and values, such as `{-family Times -size 10}`. The style words are `normal`, `bold`, `roman`, `italic`, `underline`, and `overstrike`. A name of X, such as `-adobe-times-medium-i-*-*-*-120-*`, gives the family, the weight, the slant, and the size in pixels or in tenths of points of its fields, and a `*` keeps the default.

        A size above 0 is in points, and a size below 0 is in pixels. [`tk scaling`](cmd:tk scaling) gives the count of pixels in one point.

        A named font has a name and the six attributes `-family`, `-size`, `-weight`, `-slant`, `-underline`, and `-overstrike`. A widget with a named font in its `-font` option draws again when the font changes. The standard fonts, such as `TkDefaultFont` and `TkFixedFont`, are named fonts. Each one gives the font of the theme until a script sets one of its attributes.

        ztk draws text with the faces in its package: Inter and JetBrains Mono, each with all its weights. A monospace family, such as `Courier`, gets JetBrains Mono, and each other family gets Inter. On Linux, the `ztk` program also finds the installed fonts, and a family of an installed font gets its nearest face. On Windows, DirectWrite draws the fonts of the system. The headless backend uses only the faces of the package. [`font load`](cmd:font load) adds the faces of a font file of the app, and their family comes before each other face of that name.
    }
    difference {`font actual` gives the family of the face that draws the text: `JetBrains Mono` for a monospace family, else `Inter`, or the family of an installed font or of a font file of the app. In the Tk themes (default, clam, alt, and classic) on Linux and in the headless backend, Courier, Helvetica, Times, their aliases, and the generic names draw with Liberation Mono, Sans, and Serif, fonts with the widths of those families, and `font actual` gives `Courier`, `Helvetica`, or `Times`. A name of a set of aliases of Tk gives the first name of its set (`Times`, `Helvetica`, `Courier`), so that `Times New Roman` and `times` give one family. Tk 8.6.16 gives the family that it found on the system, such as `Nimbus Sans`.}
    difference {A size in a description or in `-size` can have a fraction, such as `12.5`, and ztk drops the fraction. Tk 8.6.16 gives `expected integer but got "12.5"`.}
    difference {A size in pixels, such as `-size -20`, is kept as the size in points: `font configure F -size` gives 15. Tk 8.6.16 keeps -20.}
    difference {The errors have the `-errorcode` `NONE`, except a wrong count of arguments, the bad name of an option, and a bad value of an attribute. Tk 8.6.16 gives codes such as `TK LOOKUP FONT`.}
    difference {`font c` gives `bad option "c"`. Tk 8.6.16 gives `ambiguous option "c"`.}
    see {{font create} {font configure} {font measure} {font metrics} {tk scaling}}
    example {font measure {Courier 12} abc} 29
    example {
        font create Title -family Helvetica -size 18 -weight bold
        font actual Title -weight
    } bold
    error {font} {wrong # args: should be "font option ?arg?"} {TCL WRONGARGS}
    error {font size x} {bad option "size": must be actual, configure, create, delete, families, measure, metrics, or names} {TCL LOOKUP INDEX option size}

    subcommand create {
        synopsis {font create ?NAME? ?-option VALUE ...?}
        summary {Makes a named font.}
        description {
            Makes the named font NAME with the attributes of the options. An attribute with no option has its default: the family of the default font of the theme, the size 10, and the style `normal` and `roman`. With no NAME, the name is `font1`, `font2`, and so on.
        }
        returns {The name of the font.}
        see {{font configure} {font delete}}
        example {font create Big -size 20} Big
        example {
            font create
        } font1
        error {
            font create Dup
            font create Dup
        } {named font "Dup" already exists} NONE
        error {font create f -family} {value for "-family" option missing} {TK FONT NO_ATTRIBUTE}
        option -family {
            value NAME
            type string
            summary {The name of the family of the font, such as `Helvetica`.}
            description {
                Any name is accepted. The family selects a face as the command describes: a monospace name such as `Courier` or `monospace` gets JetBrains Mono, and the others get Inter or an installed face.
            }
            example {
                font create Fam -family Courier
                font metrics Fam -fixed
            } 1
            error {font create Fam2 -family} {value for "-family" option missing} {TK FONT NO_ATTRIBUTE}
        }
        option -size {
            value SIZE
            type integer
            default 10
            summary {The size of the font: in points above 0, in pixels below 0.}
            description {
                A size in pixels is kept as the size in points with [`tk scaling`](cmd:tk scaling). A fraction is dropped.
            }
            example {
                font create Sz -size 14
                font configure Sz -size
            } 14
            example {
                font create Px -size -20
                font configure Px -size
            } 15
            error {font create Sz2 -size big} {expected integer but got "big"} {TCL VALUE INTEGER} -tcl 8.6
            error {font create Sz2 -size big} {expected integer but got "big"} {TCL VALUE NUMBER} -tcl 9.1
        }
        option -weight {
            value WEIGHT
            type string
            default normal
            values {normal bold}
            summary {The weight of the strokes.}
            description {
                `bold` selects the bold face, and `normal` the regular face.
            }
            example {
                font create Wt -weight bold
                font actual Wt -weight
            } bold
            error {font create Wt2 -weight heavy} {bad -weight value "heavy": must be normal, or bold} {TK LOOKUP -weight heavy}
        }
        option -slant {
            value SLANT
            type string
            default roman
            values {roman italic}
            summary {The slant of the letters.}
            description {
                `italic` slants the letters, and `roman` keeps them upright.
            }
            example {
                font create Sl -slant italic
                font actual Sl -slant
            } italic
            error {font create Sl2 -slant oblique} {bad -slant value "oblique": must be roman, or italic} {TK LOOKUP -slant oblique}
        }
        option -underline {
            value BOOLEAN
            type boolean
            default 0
            summary {Draws a line under the text.}
            description {
                A true value draws a line under each line of text in the font.
            }
            example {
                font create Ul -underline yes
                font actual Ul -underline
            } 1
            error {font create Ul2 -underline maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
        }
        option -overstrike {
            value BOOLEAN
            type boolean
            default 0
            summary {Draws a line through the middle of the text.}
            description {
                A true value draws a line through each line of text in the font.
            }
            example {
                font create Os -overstrike 1
                font actual Os -overstrike
            } 1
            error {font create Os2 -overstrike x} {expected boolean value but got "x"} {TCL VALUE NUMBER}
        }
    }

    subcommand configure {
        synopsis {font configure NAME}
        synopsis {font configure NAME OPTION}
        synopsis {font configure NAME OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the attributes of a named font.}
        description {
            With no option, gives each attribute and its value. With one OPTION, gives its value. With pairs, sets the attributes, and each widget that uses the font draws again with its new size. The options are the options of [`font create`](cmd:font create).
        }
        returns {A list of options and values, a value, or an empty string.}
        see {{font create} {font actual}}
        example {
            font create Body -family Times -size 11
            font configure Body
        } {-family Times -size 11 -weight normal -slant roman -underline 0 -overstrike 0}
        example {
            font create Grow -size 9
            label .l -text Hello -font Grow
            set h [winfo reqheight .l]
            font configure Grow -size 30
            expr {[winfo reqheight .l] > $h}
        } 1
        error {font configure nofont} {named font "nofont" doesn't exist} {TK LOOKUP FONT nofont} -tcl 8.6
        error {font configure nofont} {named font "nofont" does not exist} {TK LOOKUP FONT nofont} -tcl 9.1
        error {font create C1; font configure C1 -color red} {bad option "-color": must be -family, -size, -weight, -slant, -underline, or -overstrike} {TCL LOOKUP INDEX option -color}
        error {font create C2; font configure C2 -size 10 -weight} {value for "-weight" option missing} {TK FONT NO_ATTRIBUTE}
    }

    subcommand actual {
        synopsis {font actual FONT ?-displayof WINDOW? ?OPTION? ?--? ?CHAR?}
        summary {Gives the attributes of a font description or a named font.}
        description {
            Gives the six attributes of FONT, or the value of one OPTION. An attribute that the description does not give has its default, and a standard font gives the font of the theme. A size in pixels gives the size in points.

            ztk checks `-displayof WINDOW` (it can be cut to `-d`) and CHAR, and they have no effect on the result. A name of X, such as `-adobe-times-medium-r-*-12-*`, gives its family, weight, slant, and size, as Tk does: a size in tenths of a point counts as a size in pixels. So `-size` of `-adobe-times-medium-i-*-*-*-120-*` gives 12 pixels in points: 12 with a `tk scaling` of 1, and 9 with a `tk scaling` of 1.33.
        }
        returns {A list of options and values, or one value.}
        see {{font configure} {font metrics}}
        example {font actual {Courier 10 bold}} {-family Courier -size 10 -weight bold -slant roman -underline 0 -overstrike 0}
        example {font actual {Helvetica 12} --} {-family Helvetica -size 12 -weight normal -slant roman -underline 0 -overstrike 0}
        example {font actual {Helvetica 12} -size --} 12
        example {font actual {Helvetica 12} -size} 12
        example {font actual -adobe-times-medium-i-*-*-*-120-* -family} Times
        example {font actual -adobe-times-medium-i-*-*-*-120-* -slant} italic
        example {font actual TkFixedFont -family} {JetBrains Mono}
        error {font actual} {wrong # args: should be "font actual font ?-displayof window? ?option? ?--? ?char?"} {TCL WRONGARGS} -tcl 8.6
        error {font actual} {wrong # args: should be "font actual font ?-displayof window? ?-option? ?--? ?char?"} {TCL WRONGARGS} -tcl 9.1
        error {font actual {Helvetica 12 bogus}} {unknown font style "bogus"} {TK LOOKUP FONT_STYLE bogus}
        error {font actual {Helvetica 12} -foo} {bad option "-foo": must be -family, -size, -weight, -slant, -underline, or -overstrike} {TCL LOOKUP INDEX option -foo}
        option -displayof {
            type {window}
            summary {Names the window of the display, which has no effect on the result.}
        }
    }

    subcommand delete {
        synopsis {font delete NAME ?NAME ...?}
        summary {Deletes one or more named fonts.}
        description {
            Removes each named font. A widget that has the name in its `-font` option keeps the name.
        }
        returns {An empty string.}
        see {{font create} {font names}}
        example {
            font create Tmp1
            font create Tmp2
            font delete Tmp1 Tmp2
            lsearch [font names] Tmp1
        } -1
        error {font delete Gone} {named font "Gone" doesn't exist} {TK LOOKUP FONT Gone} -tcl 8.6
        error {font delete Gone} {named font "Gone" does not exist} {TK LOOKUP FONT Gone} -tcl 9.1
        error {font delete} {wrong # args: should be "font delete fontname ?fontname ...?"} {TCL WRONGARGS}
    }

    subcommand families {
        synopsis {font families ?-displayof WINDOW?}
        summary {Gives the names of the font families that ztk knows.}
        description {
            Gives a sorted list of the five built-in names, `Courier`, `Helvetica`, `Inter`, `JetBrains Mono`, and `Times`, of the families of the installed fonts that ztk found, and of the families of [`font load`](cmd:font load), each name once. The headless backend finds no installed fonts.
        }
        returns {A list of family names.}
        see {{font actual}}
        example {font families} {Courier Helvetica Inter {JetBrains Mono} Times} -note {The headless backend gives the built-in names only.}
        error {font families all} {wrong # args: should be "font families ?-displayof window?"} {TCL WRONGARGS}
        option -displayof {
            type {window}
            summary {Names the window of the display, which has no effect on the result.}
        }
    }

    subcommand load {
        since 1.0.0-beta.10
        synopsis {font load FILENAME ?-family NAME?}
        summary {Reads a font file of the app and gives its family.}
        description {
            Reads a TrueType or OpenType font file (`.ttf` or `.otf` with TrueType outlines), or a collection of them (`.ttc`, up to 16 faces), from the folder of the app: the folder of the main script, where `ztk::style load` reads too. In a bundle or an app in one file, the folder is in the payload; on the web, the page gives the bytes by the name of the file. A name with `..` or a path out of the folder is an error, and so is a file larger than 32 MiB.

            Each face of the file gets the family of its name table, or `NAME` with `-family`. A description with that family, such as `{Brand 12 bold}`, then draws with the face of the same slant and the nearest weight, on each platform, before an installed font or a font of the system with the same name. A family of several files, such as a regular and a bold file, is one family.

            A font file is data of the app: a bad or a cut file gives an error and adds no face. A `@font-face` rule of a sheet of `ztk::style` reads a font file too (docs/styling.md).

            An app with the files `fonts/brand-regular.ttf` and `fonts/brand-bold.ttf` beside its script makes one family of them with `font load fonts/brand-regular.ttf -family Brand` and `font load fonts/brand-bold.ttf -family Brand`, and then `font create Heading -family Brand -size 16 -weight bold` draws with the bold file.
        }
        returns {The family of the first face of the file.}
        see {{font families} {font actual}}
        example {
            list [catch {font load fonts/none.ttf} message] [string match {cannot read*} $message]
        } {1 1} -note {The folder of the example has no font file.}
        error {font load ../shared/a.ttf} {file "../shared/a.ttf" is outside the app folder} NONE
        error {font load a.ttf -size 3} {bad option "-size": must be -family} {TCL LOOKUP INDEX option -size}
        error {font load} {wrong # args: should be "font load fileName ?-family name?"} {TCL WRONGARGS}
        option -family {
            type {string}
            summary {Sets the family name of the faces of the file.}
        }
    }

    subcommand measure {
        synopsis {font measure FONT ?-displayof WINDOW? TEXT}
        summary {Gives the width of a text in a font, in pixels.}
        description {
            Gives the count of pixels from the start of TEXT to its end in FONT. An empty text gives 0.
        }
        returns {A count of pixels.}
        see {{font metrics}}
        example {font measure {Courier 12} abc} 29
        example {font measure TkDefaultFont {}} 0
        error {font measure x} {wrong # args: should be "font measure font ?-displayof window? text"} {TCL WRONGARGS}
        option -displayof {
            type {window}
            summary {Names the window of the display, which has no effect on the result.}
        }
    }

    subcommand metrics {
        synopsis {font metrics FONT ?-displayof WINDOW? ?OPTION?}
        summary {Gives the heights of a font and tells if its characters have one width.}
        description {
            Gives the four metrics, or the value of one OPTION:

            - `-ascent`: the pixels from the base line to the top of the tallest letter.
            - `-descent`: the pixels from the base line to the bottom of the lowest letter.
            - `-linespace`: the pixels from one line of text to the next, the sum of the two.
            - `-fixed`: 1 when each character has the same width, and else 0.
        }
        returns {A list of metrics and values, or one value.}
        see {{font measure}}
        example {font metrics {Courier 12} -fixed} 1
        example {font metrics {Helvetica 12} -fixed} 0
        example {
            lassign [font metrics {Helvetica 12}] - a - d - l
            expr {$a + $d == $l}
        } 1
        error {font metrics {Courier 12} -width} {bad metric "-width": must be -ascent, -descent, -linespace, or -fixed} NONE -tcl 8.6
        error {font metrics {Courier 12} -width} {bad metric "-width": must be -ascent, -descent, -fixed, or -linespace} NONE -tcl 9.1
        error {font metrics {Courier 12} -ascent -descent} {wrong # args: should be "font metrics font ?-displayof window? ?option?"} {TCL WRONGARGS} -tcl 8.6
        error {font metrics {Courier 12} -ascent -descent} {wrong # args: should be "font metrics font ?-displayof window? ?-option?"} {TCL WRONGARGS} -tcl 9.1
        option -displayof {
            type {window}
            summary {Names the window of the display, which has no effect on the result.}
        }
    }

    subcommand names {
        synopsis {font names}
        summary {Gives the names of the named fonts.}
        description {
            Gives the standard fonts first, and then the fonts of `font create` in the order of their creation.
        }
        returns {A list of font names.}
        see {{font create}}
        example {font names} {TkDefaultFont TkTextFont TkFixedFont TkMenuFont TkHeadingFont TkCaptionFont TkSmallCaptionFont TkIconFont TkTooltipFont}
        example {
            font create Mine
            lindex [font names] end
        } Mine
        error {font names all} {wrong # args: should be "font names"} {TCL WRONGARGS}
    }
}
