# Themes

One script can have many looks. A theme of ztk is a stylesheet, so the same widgets and the same code take a new look with one line:

```tcl
ztk::style theme pixel
```

`ztk::style themes` gives the name of each theme. `ttk::style theme use NAME` and the flag `--theme NAME` of the `ztk` program select one in the same way. Each theme has a light and a dark scheme, and it follows the scheme of the system.

## Try each theme

The window below runs live in this page. Select a theme in the menu under the window: the window keeps its state, and each widget takes the new look at once.

<!-- live; title: One window in each theme -->
```tcl
wm title . "Settings"
set opt(sound) 1
set opt(hints) 0
set opt(speed) normal
set opt(volume) 60
ttk::frame .f -padding 8
pack .f -fill both -expand 1
ttk::notebook .f.nb
set g [ttk::frame .f.nb.game -padding 8]
.f.nb add $g -text "Game"
.f.nb add [ttk::frame .f.nb.files -padding 8] -text "Files"
.f.nb add [ttk::frame .f.nb.keys] -text "Keys" -state disabled
ttk::label $g.nl -text "Name"
ttk::entry $g.name -width 14
$g.name insert 0 "Player 1"
ttk::checkbutton $g.sound -text "Sound" -variable opt(sound)
ttk::checkbutton $g.hints -text "Hints" -variable opt(hints)
ttk::radiobutton $g.slow -text "Slow" -variable opt(speed) -value slow
ttk::radiobutton $g.normal -text "Normal" -variable opt(speed) -value normal
ttk::scale $g.vol -from 0 -to 100 -variable opt(volume)
ttk::progressbar $g.xp -value 70
grid $g.nl $g.name - - -sticky w -pady 2
grid $g.sound $g.hints $g.slow $g.normal -sticky w -pady 2 -padx {0 6}
grid $g.vol - $g.xp - -sticky we -pady 4
grid columnconfigure $g {0 2} -weight 1
listbox .f.nb.files.list -height 4
foreach s {"Slot 1  Harbor" "Slot 2  Forest" "Slot 3  Tower" "Slot 4  empty"} {
    .f.nb.files.list insert end $s
}
pack .f.nb.files.list -fill both -expand 1
ttk::frame .f.b
ttk::button .f.b.del -text "Delete"
ztk::class .f.b.del add danger
ttk::button .f.b.cancel -text "Cancel"
ttk::button .f.b.save -text "Save" -default active
pack .f.b.save .f.b.cancel -side right -padx {6 0}
pack .f.b.del -side left
pack .f.b -side bottom -fill x -pady {8 0}
pack .f.nb -fill both -expand 1
```

## The themes

| Theme | Look |
|---|---|
| `ember` | The default: warm paper, white controls, a line in the color of the text, and a green default button ([Design: Ember](design.md)). When the system asks for more contrast (`prefers-contrast: more`), Ember takes a palette with 7:1 for text and 3:1 for lines and the focus ring, and a pressed button shows the inverse fill. |
| `modern` | Round corners and an accent color, with the native touches of each platform. |
| `classic` | The reliefs and the gray of Tk on X11. |
| `default`, `clam`, `alt` | For old scripts: the geometry of the classic look, with the colors of the theme of that name of Tk. A script that measures a themed widget in one of them gets the sizes of Tk. |
| `pixel` | The console games of the 1980s: the pixel font Press Start 2P, lines of 2 pixels, stepped corners, hard shadows, and boxes like the text boxes of those games. |
| `mono` | Black and white, as the desktops of the late 1980s: lines of 1 pixel, a hard shadow of 1 pixel, and a thick ring on the default button. |
| `phosphor` | A green text terminal: the monospace font and a selection in reverse video. No glow. |
| `blueprint` | Ink on drafting paper in light, and white lines on blueprint blue in dark. |
| `deck` | A piece of equipment, after the UI of Printdeck: a grey chassis, key caps that travel, dark LCD windows with amber text, and safety orange as the one accent. The theme of TclOS. |

## Ember

```tcl
ztk::style theme ember        ;# or: ttk::style theme use ember
ttk::button .save -text Save -default active   ;# green: the safe action
ttk::button .delete -text Delete
ztk::class .delete add danger                  ;# red: it cannot be undone
```

Ember has warm paper behind white controls, a 1 px line in the color of the text, a shade under each control, and a folder tab on each panel. The accent, ember, marks focus, checks, and the selection. The default button of a view is green, and a button with the class `danger` is red. Dark mode keeps the roles and lifts each color. The style guide of `tools/guide/` makes the theme (`src/themes/ember.css`), the pictures, and the checks from one spec, `tools/guide/spec.tcl`.

[Design: Ember](design.md) has the full guide of Ember: each widget in each state, its sizes, its rules, and the design tokens.

## Reliefs

`-relief` in each theme:

- `classic` draws the six reliefs as Tk on X11 does. `raised` and `sunken` have a light side and a dark side, both shades of the background. `groove` and `ridge` are two lines in those shades. `solid` is one black line. `flat` has no border.
- In `modern`, a widget with square corners draws the reliefs as `classic` does, with the shades of its own background. These widgets are `frame`, `label`, `message`, `canvas`, `panedwindow`, `ttk::frame`, and `ttk::label`.
- In `modern`, a widget with round corners draws each relief but `flat` as one line in the border color of the theme. These widgets are `button`, `checkbutton`, `radiobutton`, `menubutton`, `labelframe`, `listbox`, `text`, and `ttk::labelframe`.

## Follow the system, or do not

```tcl
ztk::style scheme             ;# light or dark
ztk::style scheme dark        ;# set it; system follows the system again
ztk::style system             ;# scheme light contrast more transparency no-preference ...
```

A change of a setting of accessibility applies the rules again at once, and `.` gets `<<AccessibilityChanged>>`, so a script can follow it in the colors of a canvas. [`ztk::has system-contrast`](commands/has.md) and the other `system-` features tell whether the backend reads each setting.

## The pictures

The site build draws this window in each theme with `ztk --headless` (`tools/site-prepare.tcl`), from [`examples/theme-gallery.tcl`](../examples/theme-gallery.tcl).

| Theme | The window |
|---|---|
| `ember` | ![The settings window in Ember: white controls on warm paper and a green Save button](site/shots/theme-ember-light.png) |
| `modern` | ![The settings window in the modern theme: round corners and a blue accent](site/shots/theme-modern-light.png) |
| `classic` | ![The settings window in the classic theme: the gray and the reliefs of Tk](site/shots/theme-classic-light.png) |
| `pixel` | ![The settings window in Pixel: a pixel font, thick lines, and stepped corners](site/shots/theme-pixel-light.png) |
| `mono` | ![The settings window in Mono: black lines on white and a thick ring on Save](site/shots/theme-mono-light.png) |
| `phosphor` | ![The settings window in Phosphor: green text and lines on black](site/shots/theme-phosphor-light.png) |
| `blueprint` | ![The settings window in Blueprint: blue ink lines on white paper](site/shots/theme-blueprint-light.png) |

## Make a theme

A theme is CSS. Start from the variables of the modern theme, or write a full sheet:

```tcl
ztk::style add {
    :root { --bg: #f4f1e8; --fg: #20242c; --accent: #0f766e; --radius: 2px; }
    @media (prefers-color-scheme: dark) {
        :root { --bg: #15181d; --fg: #e8e6df; --accent: #5eead4; }
    }
    Button { corner-shape: step 2px; border-radius: 4px; box-shadow: 2px 2px 0 0 var(--fg); }
}
```

These properties of ztk help a custom look:

- `corner-shape: step ?LENGTH?` draws each corner as stairs of whole pixels. Pixel uses it.
- `corner-shape: squircle` draws smooth corners. Ember uses it.
- `font-smooth: never` in an `@font-face` rule draws a pixel font with only full and empty pixels.
- A url `ztk:NAME` in an `@font-face` rule reads a font file that ships with ztk, such as `ztk:PressStart2P-Regular.ttf`.
- `box-shadow` with no blur gives a hard shadow.

The [Stylesheet reference](stylesheet.md) has each selector and property. The sheets of the themes are in [`src/themes/`](../src/themes/).
