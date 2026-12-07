# `ztk::scene`

A canvas for a scene that stays cheap. The backdrop is drawn once into one image, and each animation has a frame rate and an end. With no running animation, the scene draws no frame.

## Synopsis

```tcl
ztk::scene create PATHNAME ?-OPTION VALUE ...?
ztk::scene backdrop PATHNAME SCRIPT
ztk::scene paint PATHNAME COLOR X0 Y0 X1 Y1
ztk::scene animate PATHNAME SCRIPT ?-fps N? ?-for MS?
ztk::scene stop ID
ztk::scene info PATHNAME
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `create PATHNAME` | subcommand | | Makes a canvas with the name PATHNAME, with no border and no focus ring. The options are the options of `canvas`. The scene is a normal canvas: each command of the canvas works on it. |
| `backdrop PATHNAME SCRIPT` | subcommand | | Runs SCRIPT, which draws with the commands of the canvas. `%W` in SCRIPT is PATHNAME. Then the scene takes one picture of these items, and deletes them. The picture is one image item at the bottom of the canvas, with the pixels of the screen. After a change of the size of the canvas, SCRIPT runs again when the size stops changing for 150 ms. |
| `paint PATHNAME COLOR X0 Y0 X1 Y1` | subcommand | | Fills a rectangle of the backdrop with COLOR, in the coordinates of the canvas. Use it for a small change, such as a window that lights up. The scene keeps the last color of each rectangle and puts it on each new backdrop, so a paint before the first draw or before a resize stays. |
| `animate PATHNAME SCRIPT` | subcommand | | Runs SCRIPT once for each frame, and gives an ID. The animation ends after `-for`, when SCRIPT returns `done` or `break`, or with `stop`. While the window is hidden or iconic, or the canvas is not on the screen, SCRIPT does not run. |
| `-fps N` | 1 to 120 | 30 | The most frames in each second. |
| `-for MS` | milliseconds | 10000 | The time until the animation ends. 0 means no end. |
| `stop ID` | subcommand | | Ends the animation. |
| `info PATHNAME` | subcommand | | Gives a dict: `items` (the count of items of the canvas), `bakes` (the count of draws of the backdrop), `density`, and `animations`: for each ID, `fps`, `runs`, `slow`, `worst` (in milliseconds), and `state` (`running` or `waiting`). |

## Why

A scene of many small items costs CPU in each frame, and a timer with no end keeps the app busy all day. `ztk::scene` makes the cheap way the short way:

- Draw the parts that do not move in `backdrop`. A thousand rectangles become one image.
- Move a few items in `animate`, with a low `-fps` for a slow effect.
- Give each animation an end. The scene then stops, and the app is idle.

A frame of SCRIPT that takes more than half of its time (for example 50 ms at 10 frames a second) counts as slow. The first slow frame of an animation writes one line to stderr with the scene, the script, and the time.

## Return value

`create` gives PATHNAME. `animate` gives the ID. The others give an empty string, except `info`.

## Errors

| Error | When |
|---|---|
| `"X" is not a scene` | PATHNAME was not made with `ztk::scene create`. |
| `bad -fps "N": must be 1 to 120` | A bad frame rate. |
| `bad -for "N": must be 0 or more milliseconds, 0 for no end` | A bad time. |
| `bad subcommand "X": must be create, backdrop, paint, animate, stop, or info` | Another subcommand. |

## Platforms

All platforms and the headless backend. The scene needs no capability: it uses `ztk::clock` and `after`.

## Example

A street at night. The sky and the houses are the backdrop. A walker moves for 15 seconds, and then the scene is still.

```tcl
ztk::scene create .street -width 400 -height 120 -background #0e0d1f
pack .street -fill both -expand 1
ztk::scene backdrop .street {
    set w [winfo width %W]
    for {set x 0} {$x < $w} {incr x 30} {
        %W create rectangle $x 60 [expr {$x + 26}] 120 -fill #231f45 -width 0
        for {set y 66} {$y < 110} {incr y 10} {
            %W create rectangle [expr {$x + 6}] $y [expr {$x + 10}] [expr {$y + 4}] -fill #2b2650 -width 0
        }
    }
}
.street create oval 0 100 10 110 -fill #ffd27a -width 0 -tags walker
ztk::scene animate .street {
    .street move walker 2 0
    if {[lindex [.street coords walker] 0] > [winfo width .street]} { .street move walker -410 0 }
} -fps 20 -for 15000
# A window lights up.
ztk::scene paint .street #ffd27a 36 76 40 80
```

## See also

- [`ztk::animate`](animate.md): moves options of a widget or of canvas items with easing.
- [`ztk::game`](game.md): the loop of a game at a fixed step.
- [`ztk::snapshot`](snapshot.md)
