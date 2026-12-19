# Animation

ztk moves a widget with CSS transitions, CSS keyframes, or the command `ztk::animate`. A render thread draws the frames, so a transition, a switch, or a scrollbar stays smooth while the script is busy.

**Live:** hover the buttons and toggle the switches of the [gallery](https://beetlebug.org/ztk/play/index.html?example=gallery). Drag the slider of the scale.

## CSS transitions

A change of state moves each property in `transition` from its old value to its new value.

```css
Button { transition: background-color 150ms ease, color 150ms ease; }
Button:hover { background-color: var(--accent); color: var(--accent-fg); }
Checkbutton.switch::indicator { transition: all 320ms spring(260 20 1); }
```

The timing functions are those of CSS (`ease`, `linear`, `ease-in-out`, `cubic-bezier()`, `steps()`), and `spring(stiffness damping mass)`. A spring has its own duration: the time until it rests.

A progress bar moves to a new value with the transition of `min-width` of its part `bar`, and in 200 ms with `ease-out` when the part has none. The macOS look uses the timing of AppKit:

```css
TProgressbar::bar { transition: min-width 500ms ease-in-out; }
```

A change of the stylesheets shows at once, with no transition: `ztk::style add`, `ztk::style remove`, `ztk::style load`, and a change of the scheme, the accent color, or the text size of the system. So a switch of the theme changes each widget in the same frame, and a snapshot after `update` shows the new theme. A transition that runs at the switch ends there.

## CSS keyframes

```tcl
ztk::style add {
    @keyframes pulse { from { background-color: #dbeafe; } to { background-color: #2563eb; } }
    #badge { animation: pulse 800ms ease-in-out infinite alternate; border-radius: 10px; padding: 4px 10px; }
}
label .badge -text "Live"
pack .badge -padx 20 -pady 20
```

## Move a widget

`translate` moves the paint of a widget and its children. Its place in the layout stays, so the widgets around it do not move. A keyframe animation of `translate` shakes a row of dots:

```tcl
. configure -background #16171a
ztk::style add {
    .dot { background-color: #e7e4dd; border-radius: 9px; }
    .dot.wrong { background-color: #e5484d; }
    @keyframes shake {
        0% { translate: 12px; } 20% { translate: -10px; } 40% { translate: 7px; }
        60% { translate: -4px; } 80% { translate: 2px; } 100% { translate: 0px; }
    }
    #pin.wrong { animation: shake 400ms ease-out 1; }
}
frame .pin -background #16171a
pack .pin -padx 40 -pady 40
for {set i 0} {$i < 4} {incr i} {
    frame .pin.d$i -width 18 -height 18
    ztk::class .pin.d$i add dot
    pack .pin.d$i -side left -padx 11
}
bind . <ButtonRelease-1> {
    foreach w [list .pin {*}[winfo children .pin]] { ztk::class $w add wrong }
    after 1000 { foreach w [list .pin {*}[winfo children .pin]] { ztk::class $w remove wrong } }
}
```

`transition: translate 200ms ease` moves a widget to a new `translate` when its state changes.

`scale`, `rotate`, and `transform` turn, scale, and skew a widget and its children about `transform-origin`, the center by default. Each one moves in a transition and in `@keyframes`:

```tcl
ztk::style add {
    @keyframes spin { from { rotate: 0deg; } to { rotate: 360deg; } }
    #busy { animation: spin 1s linear infinite; background-color: #ff8a4c; }
    #press { transition: scale 120ms ease-out; }
    #press:pressed { scale: 0.94; }
}
frame .busy -width 24 -height 24
button .press -text "Press me"
pack .busy .press -padx 20 -pady 10
```

A widget with a map draws as a layer: the CPU raster draws the widget and its children, maps the picture, and the renderer draws it as one image, with the same pixels on each renderer. While a map moves, the script paints each frame. A click goes to the box of the geometry manager, not to the mapped box.

## `ztk::animate`

`ztk::animate` moves widget options of the types color, distance, and number from their current values to new values.

```tcl
label .l -text "Hello" -background #dbeafe
pack .l -padx 20 -pady 20
set id [ztk::animate .l -background #2563eb -foreground white -duration 400 -easing ease-out]
```

```
ztk::animate target ?-option value ...? ?-duration ms? ?-easing name? ?-delay ms? ?-repeat count? ?-command script?
ztk::animate cancel|pause|resume id
ztk::animate info ?id?
ztk::animate reduce ?bool?
```

- The command returns an id such as `anim#1`. `cancel` keeps the shown value.
- A new animation of the same option starts from the shown value, so a fast series of changes does not jump.
- `-command` runs after the frame that showed the end value.
- A canvas item is a target too: `ztk::animate {.c tagOrId} -coords {10 10 90 60} -fill red -duration 300`.

## Reduced motion

`ztk::animate reduce 1`, `ZTK_NO_ANIMATION=1`, the setting `prefers-reduced-motion` of a browser, and the setting of the system for less motion (on Windows, the animation effects of the visual effects; on Wayland, `enable-animations` of GNOME or `AnimationDurationFactor` of KDE through the settings portal) show each end state at once. The setting of the system applies until a script calls `ztk::animate reduce` with a value.

## How smooth

On the development machine, a hover transition beside 1,000 widgets uses 1.36 ms of CPU time for a frame at the 99th percentile, and 1,000 `ztk::animate` moves at once use 7.20 ms. [Performance](performance.md) has the method.
