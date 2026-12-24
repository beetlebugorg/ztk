# Themed widgets (ttk)

ztk has these widgets of the Tk themed set: `ttk::button`, `ttk::checkbutton`, `ttk::radiobutton`, `ttk::label`, `ttk::frame`, `ttk::labelframe`, `ttk::entry`, `ttk::separator`, `ttk::sizegrip`, and the range widgets `ttk::combobox`, `ttk::spinbox`, `ttk::scale`, `ttk::scrollbar`, and `ttk::progressbar`. Each one has the options of `wish` 8.6.16, in its order, with its defaults and its error messages. `ttk::style` restyles them, and the theme sets their look.

> [!NOTE]
> You do not need `ttk` for the look. One stylesheet styles each widget, and the classic widgets have the look of the theme. A `ttk` widget with a classic twin, such as `ttk::button`, uses the code and the CSS rules of the classic widget. It adds `-style`, `-padding`, `state`, `instate`, and `identify`. Use `ttk` for the widgets that only `ttk` has: `ttk::notebook`, `ttk::treeview`, `ttk::combobox`, `ttk::progressbar`, `ttk::separator`, and `ttk::sizegrip`. Use it also to run a script that uses it.

**Live:** the [ttk window in the modern theme](https://beetlebug.org/ztk/play/index.html?example=themes), the [same window in the classic theme](https://beetlebug.org/ztk/play/index.html?example=themes-classic), and the Themed widgets card of the [gallery](https://beetlebug.org/ztk/play/index.html?example=gallery).

| Modern theme | Classic theme |
|---|---|
| ![Each ttk widget in the modern theme: a blue Accent button, Cancel, a disabled button, a check box, a switch, radio buttons, a separator, two entries, and a size grip](../site/shots/themes-light.png) | ![The same window in the classic theme, with the square reliefs of Tk](../site/shots/themes-classic-light.png) |

[`examples/themes.tcl`](../../examples/themes.tcl) is the script of both images.

## The widgets

![A ttk labelframe Account with an entry, a check button, a switch, two radio buttons, a separator, and a blue Apply button, with a status line and a size grip](../site/shots/widget-ttk-light.png)

<!-- widget: ttk; title: ttk buttons, entry, and labelframe; shot: update -->
```tcl
wm title . "Sync settings"
ttk::style configure Accent.TButton -foreground white -background #2563eb
ttk::style map Accent.TButton -background {active #1d4ed8}
ttk::frame .f -padding 16
ttk::labelframe .f.lf -text "Account" -padding 12
ttk::entry .f.lf.name -width 24
ttk::checkbutton .f.lf.notify -text "Email me" -variable notify
ttk::checkbutton .f.lf.wifi -text "Wi-Fi only" -style Switch.TCheckbutton -variable wifi
ttk::radiobutton .f.lf.s -text "Hourly" -variable every -value hour
ttk::radiobutton .f.lf.m -text "Daily" -variable every -value day
ttk::separator .f.lf.sep -orient horizontal
ttk::button .f.lf.ok -text "Apply" -style Accent.TButton -command {
    set who [.f.lf.name get]
    .f.status configure -text "Saved for $who"
}
ttk::label .f.status -text "Ready"
ttk::sizegrip .f.grip
.f.lf.name insert 0 "ada@example.com"
set notify 0; set wifi 1; set every day
grid .f.lf.name - - -sticky ew -pady {0 8}
grid .f.lf.notify .f.lf.wifi -sticky w -padx {0 12}
grid .f.lf.s .f.lf.m -sticky w -padx {0 12}
grid .f.lf.sep - - -sticky ew -pady 8
grid .f.lf.ok -sticky w
pack .f -fill both -expand 1
pack .f.lf -fill both -expand 1
pack .f.status -side left -pady {8 0}
pack .f.grip -side right -anchor se
```

| Widget | Notes |
|---|---|
| `ttk::button` | `-style Accent.TButton` is a common style for the main action. `invoke` runs `-command`. |
| `ttk::checkbutton` | `-style Switch.TCheckbutton` draws a switch, in the modern theme and in the classic theme. A variable that does not exist shows the state `alternate`. |
| `ttk::radiobutton` | Buttons with the same `-variable` form a group. A row of buttons with `-style Toolbutton` is a segmented control ([radiobutton](toggles.md#radiobutton)). |
| `ttk::label` | `-image` with `-compound` puts an image beside the text. `-wraplength` breaks the text. |
| `ttk::frame`, `ttk::labelframe` | `-padding` sets the inner space. `-labelanchor` places the title. |
| `ttk::entry` | The commands of `entry`, with `-placeholder` and validation. See [Entry and spinbox](entry.md). |
| `ttk::separator` | `-orient horizontal` or `vertical`. Use `grid -sticky ew` to stretch it. |
| `ttk::sizegrip` | A drag resizes the toplevel with `wm geometry`. |

## The range widgets

![A combobox at 1080p, a spinbox at 1, a scale at 60, a progress bar at 60 percent, and an indeterminate progress bar](../site/shots/widget-ttk-range-light.png)

<!-- widget: ttk-range; title: ttk combobox, scale, and progressbar; shot: update idletasks -->
```tcl
wm title . "Export video"
ttk::frame .f -padding 16
set level 60
ttk::label .f.lq -text Quality
ttk::combobox .f.q -values {720p 1080p 4K} -state readonly -width 8
.f.q current 1
bind .f.q <<ComboboxSelected>> {puts "quality: [.f.q get]"}
ttk::label .f.ln -text Copies
ttk::spinbox .f.n -from 1 -to 10 -width 4
.f.n set 1
ttk::label .f.lv -text Volume
ttk::scale .f.v -from 0 -to 100 -variable level
ttk::progressbar .f.p -maximum 100 -variable level
ttk::progressbar .f.busy -mode indeterminate
grid .f.lq .f.q -sticky w -pady 4
grid .f.ln .f.n -sticky w -pady 4
grid .f.lv .f.v -sticky ew -pady 4
ttk::label .f.lp -text Level
ttk::label .f.lb -text Upload
grid .f.lp .f.p -sticky ew -pady 4
grid .f.lb .f.busy -sticky ew -pady 4
grid columnconfigure .f 1 -weight 1
grid configure .f.lq .f.ln .f.lv .f.lp .f.lb -sticky w -padx {0 12}
pack .f -fill both -expand 1
after 500 {.f.busy start}
```

<!-- toy-card: tinmoon -->

| Widget | Notes |
|---|---|
| `ttk::combobox` | An entry with a list of `-values`. A press on the arrow, or the Down key, opens the list. A readonly combobox opens it on a press anywhere. `-postcommand` runs before the list opens. A choice from the list sends `<<ComboboxSelected>>`. `current` gives or sets the index of the text in `-values`, and `set` sets the text. `-placeholder` shows a hint in an empty field. |
| `ttk::spinbox` | An entry with up and down buttons. It steps through `-values`, or from `-from` to `-to` by `-increment`, with `-format` and `-wrap`. The Up and Down keys send `<<Increment>>` and `<<Decrement>>`. |
| `ttk::scale` | A slider from `-from` to `-to` (0 to 1.0 by default) with no resolution. `get` gives `-value`, and `set` runs `-command` with the new value. A `-variable` that does not exist stays unset until the value changes. |
| `ttk::scrollbar` | The overlay scrollbar of the modern theme, with `set first last`, `get`, `delta`, and `fraction`. `identify` gives `thumb` or `trough`. |
| `ttk::progressbar` | `-mode determinate` fills `-value / -maximum` of the track. `-mode indeterminate` moves a short bar. `step ?amount?` adds to the value and wraps at `-maximum`. `start ?interval?` steps it with a timer, and `stop` ends the timer. A `-variable` with text that is not a number sets the state `invalid`. The parts `::trough` and `::bar` accept CSS rules. A `height` (a horizontal bar) or a `width` (a vertical bar) on a part makes it thinner than the track, centered across it: the Windows look draws a track of 1 px under a bar of 3 px. The style gives the type: `Ring.TProgressbar` (an arc that fills), `Spinner.TProgressbar` (ticks around a circle), `Segments.Horizontal.TProgressbar` and `Segments.Vertical.TProgressbar` (cells that light up), and `Line.Horizontal.TProgressbar` (a thin line at the top edge). `-length` is the diameter of a ring and a spinner, and the `-thickness` of the style is the width of its stroke. |

The list of a combobox is a popover with a round corner and a shadow. It opens below the field, or above it when the window has no room below. The list is as wide as its longest value, and at least as wide as the field. Near the right edge of the window it moves to the left. A value that is wider than the window ends with an ellipsis, and so does a value that is too long for the field of a readonly combobox. The arrow keys move the highlight, Return chooses, and Escape or a press outside closes the list. The list fades in and slides 6 pixels in 150 ms, and it closes the same way. The determinate bar eases to a new value in 200 ms. While `start` runs, the indeterminate bar moves back and forth on the render thread, so a busy script does not stop it.

The parts for CSS: `TCombobox::arrow`, `::popdown`, `::item`, and `::item-active`; `TProgressbar::trough` and `::bar`. A `ttk::scale`, a `ttk::spinbox`, and a `ttk::scrollbar` match the rules of `Scale`, `Spinbox`, and `Scrollbar` too, and a `ttk::combobox` the rules of `Entry`.

## How they differ from the classic widgets

A `ttk` widget gets its colors, fonts, and reliefs from its style. It has no `-background`, `-foreground`, `-font`, or `-relief`. A script that names one gets `unknown option`, as in `wish`. Change the look with `ttk::style` or CSS.

| Option | Widgets | Description |
|---|---|---|
| `-style` | all | The style name, for example `Accent.TButton`. |
| `-class` | all | The class for the option database and for CSS. |
| `-padding` | button, checkbutton, radiobutton, label, frame, labelframe | The inner space: one to four distances. |
| `-image`, `-compound` | button, label | An image and its place beside the text. |
| `-underline` | button, label, labelframe | Stored. It has no effect on the look yet. |

## state and instate

A `ttk` widget has a set of state flags: `active`, `disabled`, `focus`, `pressed`, `selected`, `background`, `readonly`, `alternate`, `invalid`, `hover`, and `user1` to `user6`.

```tcl
ttk::button .b -text "Save"
.b state disabled                     ;# returns !disabled, the flags to undo it
.b instate disabled                   ;# 1
.b instate !disabled {puts enabled}   ;# runs the script only in that state
.b state !disabled
```

`-state disabled` and `-state readonly` set the same flags. Each state is a CSS pseudo-class: `TButton:disabled`, `TCheckbutton:checked`, or `:state(user1)`. See [Stylesheet reference](../stylesheet.md#ttkstyle).
