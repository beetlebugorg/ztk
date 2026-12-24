# Quick start

You need two small files to make a window. The script puts the widgets into it, and the stylesheet sets their colors and fonts. Here you write both, and at the end you have a counter that you can click. [Install](install.md) ztk first, or open the same counter in the [playground](https://beetlebug.org/ztk/play/index.html?example=counter), where you can change the script and run it.

![The counter window: the number 0, an Add one button, and a switch with the text Count by ten](site/shots/counter-light.png)

## Put widgets into the window

Save this as `counter.tcl`:

```tcl
ztk::style load counter.css
wm title . "Counter"
set count 0
set fast 0
ttk::label .value -textvariable count
ttk::button .add -text "Add one" -style Accent.TButton -command {incr count [expr {$fast ? 10 : 1}]}
ttk::checkbutton .fast -text "Count by ten" -style Switch.TCheckbutton -variable fast
pack .value .add .fast -padx 16 -pady 6
bind . <Up> {.add invoke}
```

If you know Tk, only the first line is new. `ttk::button`, `pack`, and `bind` work as in `wish`.

If you do not, look at `-textvariable count`. The label shows the variable `count`, and the button only changes that variable. You need no line that draws the label again.

## Set the colors and the fonts

Save this as `counter.css` in the same folder:

```css
#value { font-size: 32px; color: var(--accent); }
TButton.Accent { background: var(--accent); color: var(--accent-fg); border-radius: 8px; }
TButton.Accent:hover { background: var(--accent-hover); }
```

This is the CSS that you know from the web, and the names come from the script:

- `#value` is the widget `.value`.
- `TButton` is each button.
- `.Accent` is each one with the style `Accent.TButton`.

The colors have names and no numbers, such as `var(--accent)`. They come from the theme, so your window fits the light and the dark scheme of the computer, and you wrote no second set of colors.

## Run it

Go to the folder with the two files, and start the script:

```sh
ztk counter.tcl
```

Click the button, or press the up arrow. Turn on the switch, and the button counts by ten.

You can also run it with no window, for a test or for a page like this one. ztk then draws one frame and saves it as a picture:

```sh
ztk --headless --scale 2 --exit-after-frames 1 --screenshot counter.png counter.tcl
```

## Go on from here

- [All widgets](widgets/README.md), each with a live example.
- [Styling and themes](styling.md), when the look should be your own.
- [Animation](animation.md), for a button that moves.
- [On the web](web.md), to run the same script in a page.
