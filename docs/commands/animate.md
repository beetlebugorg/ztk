# `ztk::animate`

Moves options of a widget or of canvas items from their current values to new values, with easing. `next` runs a script at the next frame, for a motion that the script computes.

## Synopsis

```tcl
ztk::animate TARGET ?-OPTION VALUE ...? ?-duration MS? ?-easing EASING? ?-delay MS? ?-repeat COUNT? ?-command SCRIPT?
ztk::animate next SCRIPT
ztk::animate cancel|pause|resume ID
ztk::animate info ?ID?
ztk::animate reduce ?BOOLEAN?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `TARGET` | widget path, or `{CANVAS TAGORID}` | | The widget, or the items of a canvas. |
| `-OPTION VALUE` | option of the target | | An end value. A color moves in sRGB, a distance or an integer moves as a rounded number, and another option with a number value moves as a number. |
| `-duration` | milliseconds | 300 | The time of one run. A `spring` easing sets its own time. |
| `-easing` | easing | `ease` | `linear`, `ease`, `ease-in`, `ease-out`, `ease-in-out`, `{cubic-bezier X1 Y1 X2 Y2}`, `{steps N ?jump-start\|jump-end\|jump-none\|jump-both?}`, or `{spring ?STIFFNESS? ?DAMPING? ?MASS?}` (default `100 10 1`). |
| `-delay` | milliseconds | 0 | The wait before the first run. |
| `-repeat` | count | 1 | The count of runs. 0 repeats with no end. |
| `-command` | script | empty | Runs as an idle callback after the frame that shows the end value. |
| `next SCRIPT` | subcommand | | Runs SCRIPT one time at the start of the next frame, before layout and paint, so what the script places is in that frame. ztk adds one word to SCRIPT: the time of the frame in milliseconds, on the clock of [`ztk::clock get`](clock.md). A motion that goes on calls `next` again from inside SCRIPT, and so runs one time for each frame of the screen. When no script waits, ztk makes no frame for it. The scripts run in the order of their calls, and an error goes to `bgerror`. With more than one window, a call from inside SCRIPT waits for the next frame of the same window, so SCRIPT still runs one time for each frame of the screen. When that window gets no frame for 100 ms, as a hidden one on Wayland or macOS, the frame of another window runs the call. One `update` can make up to 9 frames, so it can run such a SCRIPT up to 9 times. |
| `cancel ID` | subcommand | | Stops the animation. The option keeps the value on the screen. A script of `next` that waits does not run. |
| `pause ID` | subcommand | | Stops the clock of the animation. |
| `resume ID` | subcommand | | Starts the clock of a paused animation again. |
| `info ?ID?` | subcommand | | With no ID, gives the ids of the running animations. With an ID, gives a dict of `-target`, `-state` (`waiting`, `running`, or `paused`), and `-elapsed` in milliseconds. |
| `reduce ?BOOLEAN?` | subcommand | the setting of the system | 1 shows each end value at once. With no value, gives the current state. |

A new animation of an option starts from the value on the screen, and the old animation of that option stops.

## Return value

A new animation and `next` give an id, such as `anim#1`. `info` gives a list or a dict. `reduce` gives 0 or 1. `cancel`, `pause`, and `resume` give an empty string.

## Errors

| Error | When |
|---|---|
| `bad window path name "W"` | No widget has the name. |
| `unknown option "-X"` | The widget has no such option. |
| `can't animate -OPTION to "V"` | The end value is no color or number. |
| `no option to animate` | The call has no option of the widget. |
| `value for "-X" missing` | An option with no value. |
| `expected a count of 0 or more but got "N"` | A negative `-duration`, `-delay`, or `-repeat`. |
| `bad easing "X": must be linear, ease, ease-in, ease-out, ease-in-out, cubic-bezier, steps, or spring` | An unknown easing. |
| `cubic-bezier needs 4 numbers`, `steps needs a count` | An easing with too few numbers. |
| `animation "ID" doesn't exist` | `cancel`, `pause`, `resume`, or `info` of an unknown id. |
| `bad option "X": must be a window path, cancel, info, next, pause, reduce, or resume` | An unknown subcommand. |

## Platforms

| Platform | Works |
|---|---|
| Windows | Yes |
| macOS | Yes |
| Linux, Wayland | Yes |
| Linux, X11 | Yes |
| Web | Yes. The browser setting `prefers-reduced-motion` turns on `reduce`. |
| iOS, Android | Yes |
| Headless | Yes. [`ztk::clock set`](clock.md) moves the time. While the clock stands, a script that calls `next` again waits for the next time. |

## Example

```tcl
label .l -text Hello -background #dbeafe
pack .l -padx 20 -pady 20
set id [ztk::animate .l -background #2563eb -foreground white -duration 400 -easing ease-out]
dict get [ztk::animate info $id] -state
```

A motion of a script, one step for each frame. The place comes from the time, so a screen with 60 frames a second and one with 144 show the same way:

```tcl
frame .card -width 80 -height 40 -background #2563eb
place .card -x 0 -y 10
proc glide {start t} {
    set p [expr {min(1.0, ($t - $start) / 300.0)}]
    place .card -x [expr {round(200 * $p)}] -y 10
    if {$p < 1.0} { ztk::animate next [list glide $start] }
}
ztk::animate next [list glide [ztk::clock get]]
```

## See also

- [`ztk::clock`](clock.md)
- [Animation](../animation.md#ztkanimate)
