# The reference of the command ztk::game. The format is the format of
# ztcl (docs/dev/reference-format.md in the ztcl repository).

command ztk::game {
    area ztk
    kind command
    since 1.0.0-beta.7
    synopsis {ztk::game SUBCOMMAND ?ARG ...?}
    summary {Runs the loop of a 2D game, reads its input as actions, and keeps its random numbers, its fit, and its saves.}
    description {
        The ensemble of the game APIs of ztk. This is stage 1 of the design: the loop, the actions, the random numbers, the fit of the view, and the saves. The sprite layer, controllers, sound, physics, and record and replay come in later stages. [Games: the loop and actions](game-loop/) has a guide.

        A script calls the ensemble by its full name, or makes a short name with `interp alias {} game {} ztk::game`. Each string of a script is data: a name of an action or of a save is a key of a table, and no text of a save goes to `eval`.
    }
    see {{ztk::game loop} {ztk::game action} {ztk::game save}}
    example {ztk::game time} 0
    error {ztk::game} {wrong # args: should be "ztk::game subcommand ?arg ...?"} {TCL WRONGARGS}
    error {ztk::game bogus} {unknown or ambiguous subcommand "bogus": must be action, axis, held, info, load, loop, pad, pause, pointers, pressed, random, released, resume, save, step, stop, time, or view} {TCL LOOKUP SUBCOMMAND bogus}

    subcommand loop {
        synopsis {ztk::game loop ?-update SCRIPT? ?-draw SCRIPT? ?-rate N? ?-budget UNITS? ?-maxsteps N? ?-pauseonblur BOOLEAN? ?-scale F? ?-time N?}
        summary {Starts the loop of the game at a fixed step, or changes its options.}
        description {
            With options, sets them and starts the loop when it does not run. The steps start at the time 0. With no option, gives the options as a dict.

            Each frame of the display adds the time since the last frame, and runs `-update` once for each whole step of that time, with the step in seconds appended. A late frame runs at most `-maxsteps` steps, and drops the rest. Then `-draw` runs once with the fraction of a step that is left (0 to 1) appended. The time comes from the frames of the backend. The loop uses no `after` timer. On the headless backend with the virtual clock (`--clock virtual`), the clock moves one step at a time, so each run gives the same steps.

            An error of a script, or a step over its budget, stops the loop and goes to `bgerror`. The app in the background, and with `-pauseonblur 1` a focus loss of the view, pause the loop and send `<<GamePause>>` to the view. The return sends `<<GameResume>>`, and the loop stays paused until `ztk::game resume`.
        }
        returns {An empty string, or the options as a dict.}
        see {{ztk::game step} {ztk::game pause} {ztk::game info}}
        option -update {
            type script
            default {}
            summary {The script of each step, with the step in seconds appended.}
            description {
                Runs at the global level at each step. The game reads its actions and moves its items here.
            }
            example {
                proc tick {dt} { set ::dt $dt }
                ztk::game loop -update tick -rate 50
                ztk::game step
                set ::dt
            } 0.02
            noerrors {Any text is a script. An error of the script at a step goes to `bgerror` and stops the loop.}
        }
        option -draw {
            type script
            default {}
            summary {The script of each frame, with the fraction of a step that is left appended.}
            description {
                Runs once for each frame of the display, after the steps of the frame. A game that moves its items in `-update` needs no `-draw`.
            }
            example {
                proc show {f} { set ::f $f }
                ztk::game loop -draw show
                ztk::game step
                set ::f
            } 0.0
            noerrors {Any text is a script. An error of the script goes to `bgerror` and stops the loop.}
        }
        option -rate {
            type integer
            default 60
            summary {The steps in each second, from 1 to 1000.}
            description {
                A step is 1/N seconds of the clock of the frames.
            }
            example {
                ztk::game loop -rate 30
                dict get [ztk::game loop] -rate
            } 30
            error {ztk::game loop -rate 0} {expected a rate from 1 to 1000 but got "0"} {ZTK GAME RATE}
        }
        option -budget {
            type integer
            default 0
            summary {The compute units of one run of the update script, or 0 for no budget.}
            description {
                A step that uses more stops the loop. `bgerror` gets the message `the update step used its budget of N compute units` with the error code `ZTK GAME BUDGET`, and the app stays live.
            }
            example {
                proc bgerror {m} { set ::err $::errorCode }
                proc spin {dt} { while 1 {} }
                ztk::game loop -update spin -budget 1000
                ztk::game step
                update
                list $::err [dict get [ztk::game info] running]
            } {{ZTK GAME BUDGET} 0}
            error {ztk::game loop -budget -1} {expected a count of 0 or more but got "-1"} {ZTK GAME BUDGET}
        }
        option -maxsteps {
            type integer
            default 5
            summary {The most steps in one frame, from 1 to 100.}
            description {
                A frame that comes late runs this many steps and drops the rest, so a long pause starts no run of catch-up steps. `ztk::game info` counts the dropped steps.
            }
            example {
                ztk::game loop -update {} -rate 60 -maxsteps 2 -time 0
                ztk::clock set [expr {[ztk::clock get] + 1000}]
                update
                list [ztk::game time] [dict get [ztk::game info] dropped]
            } {2 58}
            error {ztk::game loop -maxsteps 0} {expected a count from 1 to 100 but got "0"} {ZTK GAME MAXSTEPS}
        }
        option -pauseonblur {
            type boolean
            default 0
            summary {With 1, a focus loss of the view pauses the loop.}
            description {
                With 0, a focus loss lets go of each key that the actions hold, and the loop runs on. A hidden window pauses the loop with either value.
            }
            example {
                ztk::game loop -pauseonblur 1
                dict get [ztk::game loop] -pauseonblur
            } 1
            error {ztk::game loop -pauseonblur maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
        }
        option -scale {
            type double
            default 1.0
            summary {The seconds of the game in each second of the clock, from 0 to 16.}
            description {
                With 0.5 the game runs at half speed, and with 2 at twice the speed. The step that the update script gets stays 1/rate, so the game gives the same result for the same input at each scale: the scale changes how many steps run in a second. With 0, no step runs and the draw script runs at each frame, so a game can freeze its time and still draw.
            }
            example {
                ztk::game loop -update {} -rate 100 -scale 0.5 -time 0
                ztk::clock set [expr {[ztk::clock get] + 40}]
                update
                list [ztk::game time] [dict get [ztk::game info] scale]
            } {2 0.5}
            error {ztk::game loop -scale 17} {expected a scale from 0 to 16 but got "17"} {ZTK GAME SCALE}
        }
        option -time {
            type integer
            summary {Sets the count of steps of `ztk::game time`.}
            description {
                The count goes on over `ztk::game stop` and a new `ztk::game loop`, so a page that runs the loop only around a motion keeps one clock. `-time 0` starts it again.
            }
            example {
                ztk::game loop -update {} -scale 1 -time 0
                ztk::game step 3
                ztk::game stop
                ztk::game loop -update {}
                ztk::game step 2
                set a [ztk::game time]
                ztk::game loop -time 0
                list $a [ztk::game time]
            } {5 0}
            error {ztk::game loop -time -1} {expected a count of 0 or more but got "-1"} {ZTK GAME TIME}
        }
        example {
            ztk::game loop -update {} -rate 50
            ztk::game loop
        } {-update {} -draw {} -rate 50 -budget 0 -maxsteps 5 -pauseonblur 0 -scale 1.0}
        error {ztk::game loop -speed 2} {bad option "-speed": must be -budget, -draw, -maxsteps, -pauseonblur, -rate, -scale, -time, or -update} {TCL LOOKUP OPTION -speed}
        error {ztk::game loop -rate} {wrong # args: should be "ztk::game loop ?-option value ...?"} {TCL WRONGARGS}
    }

    subcommand stop {
        synopsis {ztk::game stop}
        summary {Stops the loop.}
        description {
            A later `ztk::game loop` starts it again at the time 0. The actions and the saves stay.
        }
        returns {An empty string.}
        example {
            ztk::game loop -update {}
            ztk::game stop
            dict get [ztk::game info] running
        } 0
        error {ztk::game stop now} {wrong # args: should be "ztk::game stop"} {TCL WRONGARGS}
    }

    subcommand pause {
        synopsis {ztk::game pause}
        summary {Pauses the steps of the loop.}
        description {
            The frames run no step and no draw until `ztk::game resume`. The time of the pause does not count.
        }
        returns {An empty string.}
        see {{ztk::game resume}}
        example {
            ztk::game loop -update {}
            ztk::game pause
            dict get [ztk::game info] paused
        } 1
        error {ztk::game pause now} {wrong # args: should be "ztk::game pause"} {TCL WRONGARGS}
    }

    subcommand resume {
        synopsis {ztk::game resume}
        summary {Resumes the steps of a paused loop.}
        description {
            The next step comes one step after the call. A pause of the app in the background also ends with this call.
        }
        returns {An empty string.}
        see {{ztk::game pause}}
        example {
            ztk::game loop -update {}
            ztk::game pause
            ztk::game resume
            dict get [ztk::game info] paused
        } 0
        error {ztk::game resume now} {wrong # args: should be "ztk::game resume"} {TCL WRONGARGS}
    }

    subcommand step {
        synopsis {ztk::game step ?COUNT?}
        summary {Runs a count of steps now, and then the draw script once.}
        description {
            Runs COUNT steps (1 by default, from 0 to 100,000), also while the loop is paused or stopped. Each step reads the actions as a step of the loop does. A test uses it to step a game by an exact count.
        }
        returns {An empty string.}
        example {
            set ::n 0
            proc tick {dt} { incr ::n }
            ztk::game loop -update tick
            ztk::game pause
            ztk::game step 10
            set ::n
        } 10
        error {ztk::game step -1} {expected a count from 0 to 100000 but got "-1"} {ZTK GAME STEP}
        error {ztk::game step x} {expected integer but got "x"} {TCL VALUE NUMBER}
    }

    subcommand time {
        synopsis {ztk::game time}
        summary {Gives the count of steps of the game.}
        description {
            The count includes the steps of `ztk::game step`. It goes on over `ztk::game stop` and a new `ztk::game loop`, and `ztk::game loop -time N` sets it. A game uses it as its clock, so a replay with the same input gives the same times. `dict get [ztk::game info] seconds` gives the time in seconds with the part of a step.
        }
        returns {An integer.}
        example {
            ztk::game loop -update {}
            ztk::game step 3
            ztk::game time
        } 3
        error {ztk::game time now} {wrong # args: should be "ztk::game time"} {TCL WRONGARGS}
    }

    subcommand info {
        synopsis {ztk::game info}
        summary {Gives the state of the loop as a dict.}
        description {
            The keys are `running`, `paused`, `rate`, `time`, `seconds` (the time of the game in seconds, with the part of a step), `scale` (the scale of `-scale`), `dropped` (the steps that late frames dropped), `frames` (the runs of the draw), `seed`, `store` (`files` when `ztk::game save` writes files, or `memory` when the saves stay in memory for the run), and `pads`, `sound`, `tilt`, and `haptics`. The last four are 0 in this stage: the game has no controller, sound, tilt, or haptics.
        }
        returns {A dict.}
        example {
            ztk::game loop -update {} -rate 30
            dict get [ztk::game info] rate
        } 30
        error {ztk::game info now} {wrong # args: should be "ztk::game info"} {TCL WRONGARGS}
    }

    subcommand random {
        synopsis {ztk::game random ?MIN MAX?}
        synopsis {ztk::game random -seed N}
        summary {Gives a number of the random generator of the game, or sets its seed.}
        description {
            With no argument, gives a float from 0 to 1, less than 1. With two integers, gives an integer from MIN to MAX, both included, each with the same chance. With two other numbers, gives a float from MIN to MAX. `-seed N` starts the generator again from the integer N. The seed at the start is 0.

            The generator is splitmix64, with integer operations only, so each platform gives the same numbers for a seed. Use it in place of `rand()`, so that a seed and the same input give the same game.
        }
        returns {A number, or an empty string for `-seed`.}
        example {
            ztk::game random -seed 1
            list [ztk::game random 1 6] [ztk::game random 1 6]
        } {6 2}
        example {
            ztk::game random -seed 0
            ztk::game random
        } 0.8833108082136426
        error {ztk::game random 6 1} {min 6 is above max 1} {ZTK GAME RANGE}
        error {ztk::game random 1} {wrong # args: should be "ztk::game random ?min max? | ztk::game random -seed n"} {TCL WRONGARGS}
    }

    subcommand action {
        synopsis {ztk::game action}
        synopsis {ztk::game action NAME}
        synopsis {ztk::game action NAME ?-keys KEYS? ?-touch ZONES? ?-pad BUTTONS?}
        summary {Names an action and the keys and the zones of the screen that press it.}
        description {
            With options, makes the action NAME, or puts a new one in its place. NAME has 1 to 64 bytes. `-keys` is a list of key names as `bind` names them, such as `space`, `Up`, and `a`. A letter key matches with and without Shift. `-touch` is a list of zones: `tap` (the whole view), `left-half`, `right-half`, `left-third`, `middle-third`, `right-third`, a box `{X0 Y0 X1 Y1}` in logical pixels of the view, or `swipe-up`, `swipe-down`, `swipe-left`, or `swipe-right`. A swipe is a move of 24 logical pixels from the start of a press.

            Each key and each pointer or finger in a zone holds the action. The first holder gives a press and the last one a release, so a key and a finger give one press, and a key that repeats gives no new press. `-pad` names the buttons of a controller. Controllers come in stage 3, so the names are kept with no effect now.

            With NAME alone, gives the options of the action. With no argument, gives the names of the actions.
        }
        returns {An empty string, the options as a dict, or a list of names.}
        see {{ztk::game pressed} {ztk::game axis} {ztk::game pointers}}
        example {
            ztk::game action jump -keys {space Up} -touch tap
            ztk::game action jump
        } {-keys {space Up} -touch tap -pad {}}
        example {
            ztk::game action fire -keys x
            ztk::game action left -touch {left-third {0 0 40 40}}
            ztk::game action
        } {jump fire left}
        error {ztk::game action jump -keys Nokey} {bad key "Nokey"} {ZTK GAME KEY Nokey}
        error {ztk::game action jump -touch top} {bad zone "top": must be tap, left-half, right-half, left-third, middle-third, right-third, swipe-up, swipe-down, swipe-left, swipe-right, or a box {x0 y0 x1 y1}} {ZTK GAME ZONE top}
        error {ztk::game action nosuch} {no action "nosuch"} {ZTK GAME ACTION nosuch}
        option -keys {
            type {list}
            summary {Sets the key names that trigger the action.}
        }
        option -touch {
            type {list}
            summary {Sets the touch zones that trigger the action.}
        }
        option -pad {
            type {list}
            summary {Sets the buttons of a controller that trigger the action.}
        }
    }

    subcommand pressed {
        synopsis {ztk::game pressed NAME}
        summary {Gives 1 when the action was pressed since the step before this step.}
        description {
            The events between two steps set the state that the next step reads. The later steps of the same frame give 0.
        }
        returns {1 or 0.}
        see {{ztk::game held} {ztk::game released}}
        example {
            ztk::game action jump -keys space
            focus .
            event generate . <KeyPress-space>
            ztk::game step
            ztk::game pressed jump
        } 1
        error {ztk::game pressed nosuch} {no action "nosuch"} {ZTK GAME ACTION nosuch}
        error {ztk::game pressed} {wrong # args: should be "ztk::game pressed name"} {TCL WRONGARGS}
    }

    subcommand held {
        synopsis {ztk::game held NAME}
        summary {Gives 1 while a key, the pointer, or a finger holds the action.}
        description {
            The state is the state at the start of the current step.
        }
        returns {1 or 0.}
        see {{ztk::game pressed} {ztk::game released}}
        example {
            ztk::game action jump -keys space
            focus .
            event generate . <KeyPress-space>
            ztk::game step 2
            ztk::game held jump
        } 1
        error {ztk::game held nosuch} {no action "nosuch"} {ZTK GAME ACTION nosuch}
    }

    subcommand released {
        synopsis {ztk::game released NAME}
        summary {Gives 1 when the last holder of the action let go since the step before this step.}
        description {
            A press and a release between two steps give a step with `pressed` and `released` both 1, and `held` 0.
        }
        returns {1 or 0.}
        see {{ztk::game pressed} {ztk::game held}}
        example {
            ztk::game action jump -keys space
            focus .
            event generate . <KeyPress-space>
            event generate . <KeyRelease-space>
            ztk::game step
            list [ztk::game pressed jump] [ztk::game held jump] [ztk::game released jump]
        } {1 0 1}
        error {ztk::game released nosuch} {no action "nosuch"} {ZTK GAME ACTION nosuch}
    }

    subcommand axis {
        synopsis {ztk::game axis NAME}
        synopsis {ztk::game axis NAME ?-keys {NEGATIVE POSITIVE}? ?-drag x|y? ?-pad AXIS? ?-tilt x|y?}
        summary {Names an axis from -1 to 1, or gives its value in this step.}
        description {
            `-keys` is a list of two lists of keys: the keys that give -1 and the keys that give 1. `-drag x` or `-drag y` adds the drag of the first pointer or finger from the start of its press, where 48 logical pixels give 1. The sum stays from -1 to 1. `-pad` and `-tilt` are kept with no effect in this stage: controllers come in stage 3, and tilt needs the capability `sensors`.

            With NAME alone, gives the value at the start of the current step.
        }
        returns {An empty string, or a number from -1 to 1.}
        see {{ztk::game action}}
        example {
            ztk::game axis move -keys {Left Right}
            focus .
            event generate . <KeyPress-Left>
            ztk::game step
            ztk::game axis move
        } -1.0
        error {ztk::game axis move -drag z} {bad drag "z": must be x or y} {ZTK GAME DRAG z}
        error {ztk::game axis nosuch} {no axis "nosuch"} {ZTK GAME AXIS nosuch}
        option -keys {
            type {list}
            summary {Sets the two lists of keys that give -1 and 1.}
        }
        option -drag {
            type {x or y}
            summary {Adds the drag of the first pointer or finger on that axis.}
        }
        option -pad {
            type {string}
            summary {Sets the axis of a controller, which has no effect yet.}
        }
        option -tilt {
            type {x or y}
            summary {Sets the tilt axis, which has no effect yet.}
        }
    }

    subcommand pointers {
        synopsis {ztk::game pointers}
        summary {Gives the pointer and the fingers on the view as a list of dicts.}
        description {
            Each dict has the keys `id`, `x`, `y`, and `state`. The id 0 is the mouse, and a finger has the id 1 or more. The point is in logical pixels of the view. STATE is `pressed` in the first step of a press, `held` later, and `released` in the step after the release, once. A press and its release between two steps give `pressed` in one step and `released` in the next step. The game sees the input from its first call of `ztk::game`. Text input stays with the Tk widgets.
        }
        returns {A list of dicts.}
        example {
            wm geometry . 200x100
            ztk::game loop -update {}
            update
            event generate . <ButtonPress-1> -x 30 -y 40
            ztk::game step
            ztk::game pointers
        } {{id 0 x 30.0 y 40.0 state pressed}}
        error {ztk::game pointers now} {wrong # args: should be "ztk::game pointers"} {TCL WRONGARGS}
    }

    subcommand pad {
        synopsis {ztk::game pad list}
        summary {Gives the controllers of the game, an empty list in this stage.}
        description {
            Controllers come in stage 3 of the design, with the events `<<PadAdded>>` and `<<PadRemoved>>`.
        }
        returns {An empty list.}
        example {ztk::game pad list} {}
        error {ztk::game pad} {wrong # args: should be "ztk::game pad list"} {TCL WRONGARGS}
    }

    subcommand view {
        synopsis {ztk::game view ?PATH?}
        synopsis {ztk::game view ?PATH? ?-size {W H}? ?-fit MODE? ?-orientation ORIENTATION? ?-fullscreen BOOLEAN?}
        summary {Fits the game into a toplevel with its zoom, or gives the options of the fit.}
        description {
            In this stage the view is a toplevel: PATH, or `.` by default. The fit sets `wm attributes PATH -zoom` and puts the game in the middle with the padding of the toplevel, inside the insets of `tk insets`. It runs again after each `<<Insets>>` and each `<Configure>` of the toplevel. The origin and the size of the game are the frame of the zones of the actions. A widget of its own for the view comes with the sprite layer in stage 2.

            With no option, gives the options as a dict.
        }
        returns {An empty string, or the options as a dict.}
        option -size {
            type list
            default {}
            summary {The logical size of the game: a width and a height, or empty for the requested size of the content.}
            description {
                A game that changes its layout with the shape of the window, such as a panel under the game in a tall window, leaves it empty.
            }
            example {
                ztk::game view . -size {320 180}
                dict get [ztk::game view] -size
            } {320 180}
            error {ztk::game view . -size {0 10}} {bad size "0 10": must be a list of a width and a height from 1 to 16384} {ZTK GAME SIZE}
        }
        option -fit {
            type string
            default none
            summary {How the game fills the room: letterbox, fill, integer, or none.}
            description {
                `letterbox` takes the largest zoom at which the game fits. `integer` takes that zoom down to a whole number, at least 1, for pixel art. `fill` takes the smallest zoom at which the game covers the room. `none` keeps a zoom of 1. The zoom stays from 0.5 to 4.
            }
            example {
                wm geometry . 400x300
                canvas .c -width 200 -height 100 -highlightthickness 0
                pack .c
                update
                ztk::game view . -size {} -fit letterbox
                wm attributes . -zoom
            } 2.0
            error {ztk::game view . -fit wide} {bad fit "wide": must be letterbox, fill, integer, or none} {ZTK GAME FIT wide}
        }
        option -orientation {
            type string
            default {}
            summary {The orientation of the screen of a phone: landscape, portrait, or any.}
            description {
                Sets `wm attributes PATH -orientation`. A desktop keeps the value with no effect.
            }
            example {
                ztk::game view . -orientation landscape
                dict get [ztk::game view] -orientation
            } landscape
            error {ztk::game view . -orientation up} {bad orientation "up": must be landscape, portrait, or any} {ZTK GAME ORIENTATION up}
        }
        option -fullscreen {
            type boolean
            default 0
            summary {With 1, the toplevel fills the screen.}
            description {
                Sets `wm attributes PATH -fullscreen`.
            }
            example {
                ztk::game view . -fullscreen 0
                dict get [ztk::game view] -fullscreen
            } 0
            error {ztk::game view . -fullscreen maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
        }
        example {ztk::game view} {-size {} -fit none -orientation {} -fullscreen 0}
        error {ztk::game view .nosuch} {bad window path name ".nosuch"} {TK LOOKUP WINDOW .nosuch}
        error {ztk::game view . -zoom 2} {bad option "-zoom": must be -fit, -fullscreen, -orientation, or -size} {TCL LOOKUP OPTION -zoom}
    }

    subcommand save {
        synopsis {ztk::game save NAME DICT}
        summary {Writes a dict as the save of a name.}
        description {
            NAME has 1 to 64 characters of `a-z`, `0-9`, `_`, and `-`, so a name cannot leave the folder of the saves. The write goes to a temporary file and then a rename, so a crash leaves the old save. A save has at most 1,048,576 bytes, and the folder at most 64 saves.

            The saves go to the folder `game-saves` of the folder that each platform uses for the data of a game, with the name of the app: `$XDG_DATA_HOME/NAME` or `~/.local/share/NAME` on Linux and the BSDs, `~/Library/Application Support/NAME` on macOS, `NAME` in the known folder Saved Games on Windows, and `tk appdata` on a phone. That needs no capability, and the first save makes the folder. With no such folder, `ztk::game save` gives an error that names the cause, with the error code `ZTK GAME SAVE FOLDER`, and writes no file in the current folder: `cannot save "NAME": HOME is not set, so the data folder of the user is not known` on Linux, the BSDs, and macOS, and `cannot save "NAME": the system gives no folder Saved Games` on Windows. A runner reads the folder when it starts, so a script cannot reach this error. On the web, the saves stay in memory for the run. The key `store` of `ztk::game info` gives `files`, `memory`, or `none`.
        }
        returns {An empty string.}
        see {{ztk::game load}}
        example {
            ztk::game save best {score 12 level 3}
            dict get [ztk::game load best] score
        } 12
        error {ztk::game save ../best {score 1}} {bad save name "../best": must be 1 to 64 characters of a-z, 0-9, _, and -} {ZTK GAME SAVE NAME}
        error {ztk::game save a/b {score 1}} {bad save name "a/b": must be 1 to 64 characters of a-z, 0-9, _, and -} {ZTK GAME SAVE NAME}
        error {ztk::game save {} {score 1}} {bad save name "": must be 1 to 64 characters of a-z, 0-9, _, and -} {ZTK GAME SAVE NAME}
        error {ztk::game save [string repeat a 65] {}} {bad save name "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa": must be 1 to 64 characters of a-z, 0-9, _, and -} {ZTK GAME SAVE NAME}
        error {ztk::game save best {score}} {missing value to go with key} {TCL VALUE DICTIONARY}
        error {ztk::game save big [list data [string repeat x 1048576]]} {the save "big" has more than 1048576 bytes} {ZTK GAME SAVE SIZE}
    }

    subcommand load {
        synopsis {ztk::game load NAME ?DEFAULT?}
        summary {Gives the save of a name over a dict of defaults.}
        description {
            Gives DEFAULT with each key of the save put over it, so a key that an older save lacks keeps its default. A name with no save, or a file that is not a save, gives DEFAULT, or an empty dict. The text of the file is read as a list, and never as a script.
        }
        returns {A dict.}
        see {{ztk::game save}}
        example {
            ztk::game save prefs {sound 0}
            ztk::game load prefs {sound 1 music 1}
        } {sound 0 music 1}
        example {ztk::game load nothing {best 0}} {best 0}
        error {ztk::game load ..} {bad save name "..": must be 1 to 64 characters of a-z, 0-9, _, and -} {ZTK GAME SAVE NAME}
        error {ztk::game load best {a}} {missing value to go with key} {TCL VALUE DICTIONARY}
    }
}
