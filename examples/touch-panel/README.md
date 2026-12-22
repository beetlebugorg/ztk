# Touch panel

An app for a touch screen of 800 by 480, the size of the common small HDMI panels: a list that a finger scrolls and lets glide, a long press that marks a row, a form with text fields and a number field and the keyboard of the screen, a live chart, and a canvas that each finger draws on. A tab bar at the bottom and a swipe on the title move between the pages. Each target is at least 56 pixels high, and nothing shows only on a hover.

On a desktop:

```sh
ztk examples/touch-panel/main.tcl
```

On a Raspberry Pi with no desktop, the direct backend draws on the panel and reads the touch screen. `ztk direct list` prints the screens and the input devices, and a command for each screen. Run the command of the panel with the path of the app in place of its script:

```sh
ztk direct list
```

`tests/touch-panel.sh` runs the app in `ztk --headless` at 800 by 480 and sends it taps, drags, a long press, a swipe, and two fingers with `ztk::inject`.
