# The reference of the command bell. The format is the format of ztcl
# (docs/dev/reference-format.md in the ztcl repository).

command bell {
    area widgets
    kind command
    since 1.0.0-beta.1
    synopsis {bell ?-displayof WINDOW? ?-nice?}
    summary {Rings the bell of the display: in ztk, the command checks its options and makes no sound.}
    description {
        In Tk, `bell` makes the sound of the display, such as a short beep, to tell the user about a bad key or a bad value. ztk has no sound, so `bell` makes no sound and shows no change. A script can call `bell` with no test of the platform.

        The command checks that each word is `-displayof` or `-nice`. It does not check the window of `-displayof`.
    }
    returns {An empty string.}
    difference {`bell` makes no sound and shows no change. In Tk 8.6.16 on X11 it rings the bell of the display.}
    difference {`bell -displayof .nope` gives an empty string, and `bell -displayof` with no window gives an empty string. Tk 8.6.16 gives the error `bad window path name ".nope"` for the first and a wrong # args error for the second.}
    difference {The error of a bad option has the `-errorcode` `NONE`. Tk 8.6.16 gives `TCL LOOKUP INDEX option` and the bad word.}
    example {bell} {}
    example {
        entry .e
        bind .e <Key-Escape> {bell}
        bind .e <Key-Escape>
    } bell -note {A binding that rings the bell on a key the entry does not use.}
    error {bell -foo} {bad option "-foo": must be -displayof or -nice} NONE
    error {bell now} {bad option "now": must be -displayof or -nice} NONE
    option -displayof {
        value WINDOW
        type window
        summary {The window whose display rings the bell.}
        description {
            In Tk, the bell rings on the display of WINDOW. ztk has one display for each app, so the value has no effect. ztk does not check that WINDOW exists.
        }
        example {bell -displayof .} {}
        noerrors {ztk accepts any value of `-displayof`.}
    }
    option -nice {
        type flag
        summary {Rings the bell with no reset of the screen saver.}
        description {
            In Tk on X11, a bell also resets the screen saver, and `-nice` leaves the screen saver as it is. ztk makes no sound and does not touch the screen saver, so the flag has no effect.
        }
        example {bell -nice} {}
        noerrors {The flag has no value, and a call with it does not fail.}
    }
}
