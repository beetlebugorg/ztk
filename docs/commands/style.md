# `ztk::style`

Adds and removes the stylesheets of the app, reads or sets the theme and the color scheme, and gives the CSS values of a widget.

## Synopsis

```tcl
ztk::style add CSS
ztk::style load FILE
ztk::style remove ID
ztk::style diagnostics ID
ztk::style get PATH NAME
ztk::style theme ?NAME?
ztk::style themes
ztk::style cursors ?web|tk?
ztk::style scheme ?light|dark|system?
ztk::style scheme PATH ?light|dark|inherit?
ztk::style system
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `add CSS` | subcommand | | Adds a stylesheet from the text `CSS`. |
| `load FILE` | subcommand | | Adds the stylesheet of a file in the folder of the main script. `FILE` is a relative path with no `..`, or a path in that folder, such as `[file join [file dirname [info script]] app.css]`. In a bundled app, also on the web, a path under `//zipfs:/app/` is a file of the app. |
| `remove ID` | subcommand | | Removes the stylesheet `ID`. |
| `diagnostics ID` | subcommand | | Gives the problems of stylesheet `ID`: the parts that the parser dropped, and each declaration whose value has no effect, such as `color: nocolor`. |
| `get PATH NAME` | subcommand | | Gives the computed value that the style of the widget `PATH` has for `NAME`: a CSS property, such as `background-color`, or a variable, such as `--accent`. See [The value of a property](#the-value-of-a-property). |
| `theme ?NAME?` | subcommand | `ember` | Sets the look to a name of `ztk::style themes`, the same as `ttk::style theme use` of the same name. `modern` is a `ttk` theme of its own; the `ttk` themes `default`, `clam`, and `alt` have the geometry of `classic` with their colors of Tk. Ember is the look of [Ember](../styling.md#ember): warm paper, white controls, a green default button, and a red `danger` class. Ember and the other themes but `modern` and `classic` look the same on each platform. With no name, gives the current look: after `ttk::style theme use clam`, `clam`. |
| `themes` | subcommand | | Gives the name of each theme, Ember first, then `modern` and `classic`. |
| `cursors ?NAME?` | subcommand | `web` in the browser, `tk` elsewhere | Sets the default cursors. `web` shows the hand over a button, a checkbutton, a radiobutton, a menubutton, a menu, and a notebook, as a web page does, and the arrow over one that is disabled. `tk` keeps the arrow there, as Tk does. With no name, gives the current setting. The text cursor over a field and the resize cursor over a sash are the same in both. |
| `scheme ?NAME?` | subcommand | `system` | Sets the color scheme to `light` or `dark`, the same as a change of the system: the styles, the title bars, and `<<SchemeChanged>>` follow it. The scheme stays at a later change of the system. `system` follows the scheme of the system again; a backend that has not given a scheme keeps the scheme in use. With no name, gives the scheme in use: `light` or `dark`. |
| `scheme PATH ?NAME?` | subcommand | `inherit` | Gives the window `PATH` a color scheme of its own, `light` or `dark`, over the scheme of the app. `inherit` follows the parent again. With no name, gives the scheme that the window of the widget `PATH` shows. See [A window with a scheme of its own](#a-window-with-a-scheme-of-its-own). |
| `system` | subcommand | | Gives the settings of the system that the styles follow, as a dict: `scheme` (`light` or `dark`), `contrast` (`more` or `no-preference`), `transparency` and `motion` (`reduce` or `no-preference`), and `text-scale`, the size of text of the system as a factor. The words are the values of the media features of CSS. |

### The value of a property

`ztk::style get` reads the style after the order of the rules, the inherited values, and the options of the widget, such as `-background`. It needs no `update`, and the widget needs no geometry manager. A state such as `:hover` counts while the widget has it, and a transition that runs gives its end. A rule of `@media (max-width: ...)` uses the width that the window has at that time.

| Value | Form |
|---|---|
| A color | `#rrggbb`, or `#rrggbbaa` for a color with an alpha. The items of a canvas take both. |
| A length | A number of logical pixels with no unit, such as `12`. A length in percent is `50%`. |
| `padding`, `margin`, `border-width`, `border-radius` | Four lengths. The sides are in the order top, right, bottom, left, and the corners start at the top left. |
| `border`, `outline` | The width, the style, and the color, such as `1 solid #c0c0c0`. `border` gives the width of the top side. |
| `box-shadow` | `none`, or the two offsets, the blur, the spread, and the color, with `inset` first for a shadow inside. |
| Another property | The words of CSS, such as `center` or `flex`. |
| A variable | The text of the stylesheet with each `var()` replaced, such as `8px`. A variable whose value is a color has the form of a color. |

A variable that has no value for the widget gives an empty string.

### A window with a scheme of its own

`ztk::style scheme .player dark` shows the toplevel `.player` in the dark scheme when the rest of the app is light. The rules of `@media (prefers-color-scheme: dark)` and the selector `:scheme(dark)` match the widgets of the window, and its title bar follows. The toplevels below it in the widget tree, such as its dialogs and its menus, follow too, until one has a scheme of its own. So a scheme of `.` applies to each window of the app.

A window with a scheme of its own matches `:root`, so its variables have the values of its scheme. One set of rules then gives both schemes, and no block needs a copy.

A change of the scheme that the window shows sends `<<SchemeChanged>>` to `PATH`. A change of the scheme of the app sends it to `.`. `ztk::style scheme` with no path gives the scheme of the app.

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
ztk::style add {
    :root { --stage: #ffffff; }
    :root:scheme(dark) { --stage: #101418; }
    Frame.stage { background-color: var(--stage); }
}
toplevel .player
frame .player.stage -width 160 -height 90
ztk::class .player.stage add stage
pack .player.stage
ztk::style scheme .player dark
puts "[ztk::style scheme] [ztk::style scheme .player] [ztk::style get .player.stage --stage]"
```

<!-- tab: Zig -->

```zig
_ = try ui.styleAdd(":root { --stage: #ffffff; } :root:scheme(dark) { --stage: #101418; }");
const player = try ztk.Toplevel.create(&ui, ui.root(), .{});
try player.widget.styleSetWindowScheme("dark");
```

<!-- tab: Go -->

```go
ztk.StyleAdd(":root { --stage: #ffffff; } :root:scheme(dark) { --stage: #101418; }")
player, _ := ztk.NewToplevel(ztk.Root(), ztk.ToplevelOptions{})
player.StyleSetWindowScheme("dark")
```

<!-- tab: Rust -->

```rust
ztk.style_add(":root { --stage: #ffffff; } :root:scheme(dark) { --stage: #101418; }")?;
let player = ztk.toplevel(&ztk.root(), ToplevelOptions::default())?;
player.w.style_set_window_scheme("dark")?;
```

<!-- end tabs -->

## Return value

`add` and `load` give the id of the stylesheet, such as `style1`. `diagnostics` gives a list of `{LINE MESSAGE}` pairs, in the order of the lines. A value that the property cannot take gives `bad value VALUE for PROPERTY`. A value with `var()` is not checked, because it depends on the widget. When a widget takes a declaration whose `var()` reads more than 65,536 tokens, the sheet gets the diagnostic `PROPERTY: var() reads more than 65536 tokens`. A diagnostic also names a value that ztk does not support, such as `display: table`. The declaration stays in the sheet. `theme` with no name gives the name of the current theme. `themes` gives a list of names. `cursors` with no name gives `web` or `tk`. `scheme` with no name, also after `PATH`, gives `light` or `dark`. `system` gives a dict. `get` gives a value. The other subcommands give an empty string.

## Errors

| Error | When |
|---|---|
| `ztk::style load is not allowed` | The embedder gave no style folder. |
| `file "FILE" is outside the style folder` | `FILE` is empty, is an absolute path outside the folder, has `..`, or leaves the folder. |
| `cannot read "FILE": ERROR` | The file does not open. |
| `bad style id "X"` | `remove` or `diagnostics` of a word that is no style id. |
| `bad window path name "PATH"` | `get` or `scheme` of a widget that does not exist. |
| `bad property "X": must be a CSS property or a variable --name` | `get` of a name that is no property of ztk. |
| `bad theme "X": must be ember, modern, classic, pixel, mono, phosphor, blueprint, or deck` | An unknown theme. The message lists each name of `ztk::style themes`. |
| `bad cursors "X": must be tk or web` | An unknown setting of `cursors`. |
| `bad scheme "X": must be dark, light, or system` | An unknown setting of `scheme`. |
| `bad scheme "X": must be dark, inherit, or light` | An unknown scheme of a window. |
| `window "PATH" isn't a top-level window` | A scheme for a widget that is no toplevel. |
| `wrong # args: should be "ztk::style scheme ?light\|dark\|system?"` | `scheme` with more than one word. |
| `bad option "X": must be add, cursors, diagnostics, get, load, remove, scheme, system, theme, or themes` | An unknown subcommand. |

## Platforms

| Platform | Works |
|---|---|
| Windows | Yes |
| macOS | Yes |
| Linux, Wayland | Yes |
| Linux, X11 | Yes |
| Web | Yes |
| iOS, Android | Yes |
| Headless | Yes |

**Cursors in the browser.** In the web build, the cursor is the cursor of the browser: ztk sets the CSS `cursor` of the canvas after each frame, and draws none of its own. The `-cursor` names of Tk give these CSS cursors, and on the native platforms the cursor of the system with the same shape:

| `-cursor` | CSS cursor |
|---|---|
| `arrow`, `left_ptr`, `top_left_arrow` | `default` |
| `hand1`, `hand2`, `pointinghand` | `pointer` |
| `xterm`, `ibeam` | `text` |
| `watch`, `spinning` | `wait` |
| `crosshair`, `cross`, `tcross` | `crosshair` |
| `fleur`, `size` | `move` |
| `question_arrow` | `help` |
| `openhand`, `closedhand` | `grab`, `grabbing` |
| `no`, `circle`, `notallowed`, `X_cursor` | `not-allowed` |
| `sb_h_double_arrow`, `size_we`, `left_side`, `right_side`, `resizeleftright` | `ew-resize` |
| `sb_v_double_arrow`, `size_ns`, `top_side`, `bottom_side`, `double_arrow`, `resizeupdown` | `ns-resize` |
| `size_nw_se`, `top_left_corner`, `bottom_right_corner` | `nwse-resize` |
| `size_ne_sw`, `top_right_corner`, `bottom_left_corner` | `nesw-resize` |

A stylesheet can also set the CSS property `cursor` of a class. With `ztk::style cursors web`, the default in the browser, a button and the other controls of the table above show the hand.

## Example

```tcl
set id [ztk::style add {
    Button.big { font-size: 18px; padding: 10px 20px; }
}]
button .go -text Go
ztk::class .go add big
pack .go
puts [ztk::style diagnostics $id]
# A value with no effect, and a value that ztk does not support.
puts [ztk::style diagnostics [ztk::style add {Label { color: nocolor; display: grid; width: 50%; }}]]
puts [ztk::style diagnostics [ztk::style add {Frame { display: table; }}]]
puts [ztk::style themes]
ztk::style scheme dark
puts [ztk::style scheme]
puts [dict keys [ztk::style system]]
```

```text

{1 {bad value nocolor for color}}
{1 {display: table is not supported}}
ember modern classic pixel mono phosphor blueprint deck
dark
scheme contrast transparency motion text-scale
```

### The colors of a stylesheet on a canvas

A canvas draws with the colors of the variables, and draws again when the scheme changes. The value of a color is an option value of a canvas item with no change.

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
ztk::style add {
    :root { --bar: #2563eb; }
    @media (prefers-color-scheme: dark) { :root { --bar: #93c5fd; } }
}
canvas .chart -width 120 -height 60
.chart create rectangle 10 10 40 50 -tags bar
proc paint {} {
    .chart itemconfigure bar -fill [ztk::style get .chart --bar]
}
bind . <<SchemeChanged>> paint
paint
pack .chart
```

<!-- tab: Zig -->

```zig
_ = try ui.styleAdd(":root { --bar: #2563eb; }");
const chart = try ztk.Canvas.create(&ui, ui.root(), .{ .width = 120, .height = 60 });
// The text of a result is valid until the next call.
var buf: [16]u8 = undefined;
const fill = try std.fmt.bufPrint(&buf, "{s}", .{try chart.widget.styleGet("--bar")});
_ = try chart.widget.canvasCreateItem(.{ .kind = "rectangle", .coords = "10 10 40 50", .fill = fill });
try chart.widget.pack(.{});
```

<!-- tab: Go -->

```go
ztk.StyleAdd(":root { --bar: #2563eb; }")
chart, _ := ztk.NewCanvas(ztk.Root(), ztk.CanvasOptions{Width: ztk.Ptr(120), Height: ztk.Ptr(60)})
fill, _ := chart.StyleGet("--bar")
chart.CanvasCreateItem("rectangle", "10 10 40 50", ztk.CanvasItem{Fill: ztk.Ptr(fill)})
chart.Pack(ztk.Pack{})
```

<!-- tab: Rust -->

```rust
ztk.style_add(":root { --bar: #2563eb; }")?;
let chart = ztk.canvas(&ztk.root(), CanvasOptions { width: Some(120), height: Some(60), ..Default::default() })?;
let fill = chart.w.style_get("--bar")?;
chart.w.canvas_create_item("rectangle", "10 10 40 50", CanvasItem { fill: Some(fill), ..Default::default() })?;
chart.w.pack(Pack::default())?;
```

<!-- end tabs -->

## See also

- [`ztk::class`](class.md)
- [Styling and themes](../styling.md)
