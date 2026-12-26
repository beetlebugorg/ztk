# Styling and themes

A stylesheet in a subset of CSS gives each widget its look. The widget tree is the document. The default theme is `modern`, with a light and a dark scheme. The theme `classic` has the sizes and the colors of Tk on X11.

**Live:** the [status board](https://beetlebug.org/ztk/play/index.html?example=dashboard) and the [sign-in form](https://beetlebug.org/ztk/play/index.html?example=signin) each have a stylesheet. The playground shows it next to the script.

## Load a stylesheet

```tcl
ztk::style load app.css       ;# a file in the folder of the script
ztk::style add {
    Button.big { font-size: 18px; padding: 10px 20px; box-shadow: 0 2px 6px var(--shadow); }
    Frame.card { background: linear-gradient(135deg, #2563eb, #7c3aed); border-radius: 12px; }
}
button .go -text "Go"
ztk::class .go add big
```

## Selectors

| CSS | Matches |
|---|---|
| `Button` | The class of the widget (`winfo class`). `TButton` is the `ttk` button. |
| `#ok` | The last part of the path: `#ok` matches `.f.ok`. |
| `.big` | A style class. `ztk::class path add big` adds one to a classic widget. A `ttk` style `Big.TButton` is the selector `TButton.Big`. |
| `Button.primary` | A style class on a classic widget gives the same look as a `ttk` style: `ztk::class .b add primary` on a `button` looks the same as `-style Primary.TButton` on a `ttk::button`, because the rules of `Button` also match `TButton`. |
| `A B`, `A > B` | A descendant and a child in the widget tree. |
| `:hover`, `:active`, `:focus`, `:disabled`, `:checked`, `:read-only`, `:invalid`, `:indeterminate`, `:placeholder-shown`, `:scrolling` | The states of the widget. |
| `:focus-visible` | The widget has the focus and shows it: the last input before the focus was a key, or the widget takes typed text. See [The focus ring](#the-focus-ring). |
| `:default` | A button with `-default active`, of Tk or of ttk: the default button of a dialog. The themes draw it as `Button.primary`. |
| `:scheme(dark)`, `:scheme(light)` | The color scheme that the window of the widget shows. `:root:scheme(dark) { --bg: #101418; }` sets a variable for the dark scheme with no `@media` block. |
| `:state(user1)`, `:state(!hover)` | Any state flag of Tk, and its negation. |
| `::indicator`, `::thumb`, `::trough`, `::slider`, `::tooltip`, `::placeholder` | A part of a widget. Each widget page names its parts. |
| `--name` and `var(--name)` | Variables. They inherit down the tree. The variables of one declaration can have up to 65,536 tokens in all: a longer value is not valid, and gives a line in `ztk::style diagnostics`. |
| `@media (prefers-color-scheme: dark)` | The dark scheme. It is the scheme of the window of the widget ([`ztk::style scheme PATH`](commands/style.md#a-window-with-a-scheme-of-its-own)). |
| `@media (max-width: 600px)`, `(min-width: 601px)` | The width of the toplevel of the widget, in logical pixels. A resize of the window applies the rules again. Only `px` is a unit. |
| `@media (max-height: 480px)`, `(min-height: 481px)` | The height of the toplevel of the widget, in the same way: a phone on its side, or a low window. |
| `@container (min-width: 300px)`, `@container NAME (max-height: 200px)` | The size of a container around the widget ([Container queries](#container-queries)). |
| `@media (pointer: coarse)`, `(pointer: fine)` | A touch screen (`tk touchscreen`), or a mouse. |
| `@media … { @media … { } }` | Both conditions. Blocks can be 32 levels deep. A deeper block is left out, with a line in `ztk::style diagnostics`. |
| `@media (prefers-contrast: more)`, `(prefers-contrast: no-preference)` | The setting of more contrast of the system: Increase contrast on macOS, Increase contrast (Darker colors) on iOS, High contrast on Linux (the key `contrast` of the settings portal), and a contrast theme on Windows. The macOS theme gives the text full strength and makes the strokes and separators stronger. On Windows the variables `--system-canvas`, `--system-canvas-text`, `--system-highlight`, `--system-highlight-text`, `--system-link-text`, `--system-gray-text`, `--system-button-face`, and `--system-button-text` hold the colors of the contrast theme, and the Fluent theme draws with them: the text, the strokes, the dividers, the focus ring, and the thumbs in the color of the text. |
| `@media (prefers-reduced-transparency: reduce)`, `(… no-preference)` | The setting Reduce transparency of macOS and iOS, and Transparency effects off on Windows. |
| `@media (prefers-reduced-motion: reduce)`, `(… no-preference)` | The setting of less motion of the system. It follows the system after `ztk::animate reduce` too, which changes only the animations. |
| `@media (-ztk-scrollbars: always)`, `(-ztk-scrollbars: overlay)` | The scroll bars of the system always show, or show only while a view scrolls. On macOS it follows the setting "Show scroll bars" (`NSScroller.preferredScrollerStyle`), and it changes at once when the setting changes or a mouse comes or goes. The other systems give `overlay`. |

## Container queries

`@media` asks about the window. `@container` asks about the nearest container around the widget, so one card or one panel can change its look at its own width in each place of the window.

```tcl
ztk::style add {
    Frame.card { container-type: inline-size; }
    Frame.card > Frame { display: flex; flex-direction: column; }
    @container (min-width: 320px) {
        Frame.card > Frame { flex-direction: row; }
    }
}
```

| Property | Values |
|---|---|
| `container-type` | `normal` (no container), `inline-size` (a query of the width), or `size` (a query of the width and of the height) |
| `container-name` | `none`, or one or more names |
| `container` | `NAME / TYPE`, such as `card / inline-size` |

- The condition is `(min-width: N)`, `(max-width: N)`, `(min-height: N)`, `(max-height: N)`, or several of them with `and`. N is in `px`. `@container card (min-width: 320px)` asks the nearest container with the name `card`, and `@container card` alone asks if there is one. `not`, `or`, a list with commas, and `style()` give a diagnostic.
- The size is the content box of the container: its size less its border and its padding. A rule never applies to the container itself, only to the widgets and the parts below it. The search ends at the toplevel.
- The content of a container does not give it a width, and with `size` no height. Its requested size is `-width` and `-height`, or the size of an empty frame, so the container needs a size from its layout, such as `-fill x` or `flex: 1`. This rule of CSS keeps a query from a change of the size that it asks about.
- A layout around the container can still make a loop, such as a column that wraps by the height of the container. ztk stops after 8 passes in one update and keeps the last layout.
- A resize applies the rules again only when the size of a container crosses a limit. With no `@container` rule, the layout does no work for containers.

## Fonts of the app

A `@font-face` rule reads a font file of the app, as `font load` does, and its `font-family` names the faces:

```css
@font-face {
  font-family: "Brand Sans";
  src: url(fonts/brand.woff2) format("woff2"), url(fonts/brand.ttf) format("truetype");
  font-weight: 400;
}
Label { font-family: "Brand Sans" }
```

A pixel font gets `font-smooth: never` in its rule. Each glyph then has only full and empty pixels, and it starts on a whole device pixel. A pixel font is sharp at a size where one pixel of its grid is a whole count of device pixels, such as 8, 16, or 24 for a font on a grid of 8.

The rule reads the first url of `src` that loads: a TrueType or OpenType file, or a collection, of up to 32 MiB. A url of `ztk::style load` is beside the sheet, and a url of `ztk::style add` is in the folder of the app. A url with `..`, a path from the root, or a scheme such as `https://` is an error. `font-weight` and `font-style` replace the weight and the slant of the file. ztk reads no WOFF or WOFF2 file, so a `src` lists a `.ttf` or `.otf` file too. A rule with no file that loads adds a line to `ztk::style diagnostics`. The faces stay after `ztk::style remove`.

## Properties

`color`, `background` (a color or a `linear-gradient` of up to 8 colors, with stop positions in percent; a position in another unit counts as no position, and gives a diagnostic), `border`, `border-radius`, `corner-shape` (`round`; `squircle`: a superellipse of degree 4 in place of the arc, with the same radius, and a pill or a circle stays round; `step ?LENGTH?`: stairs of LENGTH logical pixels, 2 by default, on the arc of the radius. Ember sets `squircle` on each widget. A step is a whole count of device pixels, and each radius becomes a whole count of steps, so each pixel of a corner is full or empty), `border-style` (`solid`, `dashed`, `dotted`, `double`, `none`, `hidden`, `inset`, `outset`, `groove`, `ridge`, and the Tk names `raised` and `sunken`; a box with round corners draws `dashed`, `dotted`, and `double` solid), `padding`, `font-family`, `font-size`, `font-weight` (a number from 100 to 900, `normal`, or `bold`), `font-style` (`normal`, `italic`, or `oblique`), `font-variant-numeric`, `width-hold`, and `layout-animation` (see below), `opacity`, `box-shadow` (with `inset`: the shadow falls inward from the inside edge and follows the round corners), `outline`, `corner-flare` (a ztk property, `R ?OFFSET?`: the bottom corners flare outward with a concave curve of radius R into the surface below, as a folder tab joins its page; the ring of a spread `box-shadow` and the side border follow the same curve), `min-width`, `min-height`, `translate` (`none`, `X`, or `X Y` in lengths), `scale` (`none`, `S`, or `SX SY`, numbers or percents), `rotate` (`none` or an angle in `deg`, `rad`, `grad`, or `turn`), `transform` (`none` or a list of `translate()`, `translateX()`, `translateY()`, `scale()`, `scaleX()`, `scaleY()`, `rotate()`, `skew()`, `skewX()`, `skewY()`, and `matrix()`), and `transform-origin` (the center by default; keywords, lengths, and percents). These five move the paint of the widget and its children, in the order of CSS: the translate, then about the origin the rotate, the scale, and the functions of `transform`. The layout, `winfo`, and the hit tests keep the place and the box of the geometry manager. A percentage in a translate, and the 3D functions, are not supported (see [Animation](animation.md)), `caret-color`, `cursor`, `text-align`, `text-overflow` (`clip`, the default, or `ellipsis`: a line of the text of a label, a button, a menu entry, a tab, or a cell that is wider than its box ends with an ellipsis in the box, at a character), `text-decoration` (`none`, `underline`, `line-through`, or both: a line under the text of a label, a button, a menu entry, a tab, or a cell, or through it, in the color of the text; a Tk font with `underline` or `overstrike` draws the same lines; it does not inherit), `backdrop`, `backdrop-filter` (see below), `letter-spacing` (`normal`, a length, or a percent of the font size: the space after each character; it inherits), `line-height` (`normal`, a number that is a factor of the font size, a length, or a percent of the font size: the height of each line of a text, with the rest of the height half above and half below the glyphs; it inherits, and a number stays a factor in a child with another font size), `transition`, `aspect-ratio` ([The ratio of an item](flex.md#the-ratio-of-an-item)), and `animation`. `display: flex`, `display: grid`, and their properties lay out the children of a container, and `overflow` scrolls them ([Flex layout](flex.md)). `display: none` hides a widget under each geometry manager: `pack`, `grid`, `place`, and a flex or grid container. The widget is not mapped and gets no space, and it shows again when the rule no longer matches. Lengths in percent are supported in `font-size`, `border-radius`, `opacity`, `letter-spacing`, `line-height`, and the sizes, the margins, and the gaps of the flex and the grid layout. `ztk::style diagnostics` names each value that ztk does not support, and each value that has an effect only on an item of a flex or grid container when it matches a widget that is not one: a length in percent of a size or a margin, and a property of an item such as `flex-grow`, `order`, or `grid-column`.

`font-variant-numeric` sets the width of the digits 0 to 9. With `tabular-nums`, each digit has the width of the widest digit, so a number of one length has one width and the text after it does not move. `proportional-nums` (or `normal`) keeps the width of each digit of the font. `auto`, the default, gives tabular digits to text that changes: the text of a `-textvariable`, a `-text` that the script changes after the widget shows, and the value of a progress bar, a spinbox, or a scale. A count, a timer, or a percentage needs no code in the app to keep its width. ztk gives each digit the width of the widest digit of the face and centers it in that width, so a font with no `tnum` feature gets tabular digits too. The property inherits.

`width-hold` keeps a width that changes back and forth. When the text of a widget changes (by the same rule as `auto` above) and its width shrinks less than 1 second after the last change of its width, the geometry managers (`pack`, `grid`, `place`, flex, and a notebook) keep the wider width. The width shrinks 1 second after the changes stop. So a number that goes 9, 10, 9 does not move the widgets next to it back and forth. A wider width shows at once. `winfo reqwidth` gives the measured width, as in Tk. `width-hold: none` turns the hold off, and `auto`, the default, turns it on. The property does not inherit.

`@starting-style { ... }` gives a new widget the style from which it starts. The rules in the block count only for the first frame of a widget, and its `transition` then moves it to its true style: `Label { transition: opacity 150ms } @starting-style { Label { opacity: 0 } }` fades each new label in. When an app opens, each widget is new, so a rule for a whole class such as `Label` also fades the first window in: a class of its own for the rows that come later, such as `.row`, is the better choice. A widget with no `transition` has its true style at once, and so has each widget with less motion (`ztk::animate reduce`). The block takes no condition; it can stand inside `@media`. A widget that the program hid and shows again, after `grid remove`, `pack forget`, or another tab of a notebook, and with each widget in it, starts from the block once more. A window in a `text` or a `canvas` that scrolls out of the view and in again does not, and neither does a window that comes back from an icon. A widget that goes away has no transition yet.

`layout-animation` moves a widget to its new place. When `pack`, `grid`, `place`, flex, or a notebook moves a widget that the last frame painted, the widget and its children go from the old place to the new place over 120 ms with an ease-out curve. `winfo` and the clicks see the new place at once. A new widget, a change of size, and a resize of the window by the user take effect at once. `ZTK_NO_ANIMATION=1` and the setting of the system for less motion (`ztk::animate reduce`) turn the moves off. `layout-animation: none` turns them off for a widget, and `auto`, the default, turns them on. The property does not inherit.

The built-in Inter is a variable font, so it draws each `font-weight` from 100 to 900 as that weight. A family of the app's font files or of the system uses its face with the nearest weight. `font-style: italic` uses an italic face of the family. A face with no italic, such as the built-in Inter, gets a slant of 12 degrees, as a browser does. A fallback face that ztk draws gets the same slant. The glyphs that a font of the system draws, such as CJK text with no face of the app, stay upright.

### Materials of the system

`backdrop` puts a material of the system in place of the background of a widget: the blur of the desktop and the windows behind, as the sidebars of Finder and the popovers of macOS show. The values are `sidebar`, `menu`, `popover`, `titlebar`, `header`, `sheet`, `window`, `hud`, `tooltip`, `content`, `under-window`, `under-page`, `selection`, and `none` (the default). On macOS each value is the NSVisualEffectView material of the same name, with the blending of the window behind and the state of the key window, and Reduce transparency of System Settings turns it into a solid color. On Windows 11 a window has one system backdrop under each hole: Mica for `window`, `content`, `sidebar`, `titlebar`, `header`, `under-window`, and `under-page`, and Acrylic for `menu`, `popover`, `tooltip`, `hud`, `sheet`, and `selection`, from the first material of the frame. The Fluent sheet gives Mica to each toplevel, with clear frames and labels. A window of the CPU renderer shows no material. On a backend with no materials (Linux, the web, and headless), `backdrop` has no effect and the `background` shows, so a rule gives both:

```css
Frame.sidebar {
  backdrop: sidebar;
  background-color: #ececec;  /* where there is no material */
}
```

The border, the corners (`border-radius`), and the children of the widget draw over the material. `backdrop` does not pass to the children.

`backdrop-filter: blur(R)` gives the material `popover`: the blur of the system, with its own radius. ztk does not blur the widgets of its own window behind the widget, and a backend with no materials draws the `background`. So each `blur()` gives a diagnostic that says so. `backdrop-filter: none` is `backdrop: none`, and the other filter functions give a diagnostic.

The modern theme sets the variables `--bg`, `--fg`, `--muted`, `--accent`, `--accent-fg`, `--accent-hover`, `--border`, `--field-bg`, `--radius`, and `--shadow`. Set them on `:root` to change the colors of each widget at once.

[`ztk::style get`](commands/style.md#the-value-of-a-property) gives a script the value of a property or a variable for a widget, so a canvas can draw with the colors of the stylesheet: `ztk::style get .chart --accent`.

## The order of the rules

From the lowest to the highest:

1. The theme sheet, and its sheet for the platform.
2. The settings of `ttk::style configure` and `ttk::style map`.
3. Your stylesheets (`ztk::style load` and `ztk::style add`).
4. The options that the script sets on a widget, such as `-background red`.

Inside one level, the specificity and then the order decide, as in CSS.

A `-background` of the script with no text color of the script keeps text that can be read on it. When the `color` comes from the theme (level 1) and has less than 4.5 to 1 on that fill, ztk draws the text black or white, whichever has more contrast: 3 to 1 for a disabled widget, and 4.5 to 1 for the placeholder of an entry. A `color` of levels 2 to 4, or an `-foreground`, stays as it is ([Differences from Tk](differences.md)).

## The focus ring

`:focus` matches the widget with the focus. `:focus-visible` matches it only while it shows the focus, as in a browser:

| The last input | `:focus-visible` |
|---|---|
| A key: Tab, an arrow in a group, a mnemonic, or a key after a click | It matches. |
| A button of the mouse, or a tap | It does not match. |
| None yet | It matches. On a touch screen it does not. |

- `focus .w` of a script follows the last input. A dialog that a click opens shows no ring on its first button, and one that a key opens shows it.
- A modifier key alone and a shortcut such as Control-S do not show the ring where the focus is.
- An entry, a spinbox, a combobox, a text, and a terminal always match. A readonly combobox is a button, so it follows the last input.
- `ttk` has the one state `focus` for both. A script that sets it on a widget with no focus (`.b state focus`) shows the ring.

A ring that fades has its place and its size at rest, and only its color changes. With `outline` only in the rule `:focus-visible`, the transition also moves its width:

```css
Button { outline: 2px solid transparent; outline-offset: 1px; transition: outline-color 120ms ease; }
Button:focus-visible { outline-color: #588af5; }
```

A negative `outline-offset` puts the ring inside the box, so a field shows its focus and keeps its size: `Entry { outline: 2px solid transparent; outline-offset: -2px; }`.

The themes `classic`, `default`, `clam`, and `alt` show each focus, as Tk does.

## Themes

```tcl
ztk::style theme classic      ;# or modern, ember, pixel, ...
ttk::style theme use classic  ;# the same for the ttk names
ztk::style themes             ;# ember modern classic pixel mono phosphor blueprint deck
ztk::style scheme             ;# light or dark
ztk::style scheme dark        ;# set it; system follows the system again
ztk::style scheme . light     ;# the scheme of one window and the windows below it
ztk::style system             ;# scheme light contrast more transparency no-preference ...
```

A change of a setting of accessibility applies the rules again at once, and `.` gets `<<AccessibilityChanged>>`, so a script can follow it in the colors of a canvas. [`ztk::has system-contrast`](commands/has.md) and the other `system-` features tell whether the backend reads each setting.

| Theme | Look |
|---|---|
| `modern` | Round corners, an accent color, overlay scrollbars, and a dark scheme, with the native touches of the platform (Fluent on Windows, Aqua on macOS). |
| `classic` | The reliefs and the gray of Tk on X11, with square corners. |
| `default`, `clam`, `alt` | For old scripts: the geometry of the classic look, with the colors of the theme of that name of Tk. A script that measures a themed widget in one of them gets the sizes of Tk. |
| `ember` | The default. The modern widgets in the design of Ember (below). It looks the same on each platform. |
| `pixel` | The console games of the 1980s: the pixel font Press Start 2P, lines of 2 pixels, corners in steps of 2 pixels, hard shadows, and a palette of its own. The panels, the menus, and the dialogs are text boxes. A light and a dark scheme. |
| `mono` | The desktops of the late 1980s in black and white: lines of 1 pixel, round buttons, square boxes with a hard shadow of 1 pixel, a thick ring on the default button, and a selection in reverse. The dark scheme is the reverse. |
| `phosphor` | A green text terminal: green text on a black screen, the monospace font, square corners, and a selection in reverse video. No glow. The same in light and dark. |
| `blueprint` | A technical drawing: ink on drafting paper in light, and white lines on blueprint blue in dark. Square corners, lines of 1 pixel, and the monospace font in the fields. |
| `deck` | A piece of equipment, after the UI of Printdeck: a grey chassis with module plates, key caps that travel when pressed, LCD windows with amber text for the fields and the lists, LED check boxes, and safety orange as the one accent. Red is only for what stops or deletes. Monospace type and sharp edges. The light scheme is the day chassis, and the dark scheme is the night chassis. TclOS uses it for each part of its screen. |

The [Themed widgets page](widgets/ttk.md) shows one window in the modern and classic themes. The page [Themes](themes.md) has one live window in each theme, with a picture of each.

### Ember

```tcl
ztk::style theme ember        ;# or: ttk::style theme use ember
ttk::button .save -text Save -default active   ;# green: the safe action
ttk::button .delete -text Delete
ztk::class .delete add danger                  ;# red: it cannot be undone
```

Ember has warm paper behind white controls, a 1 px line in the color of the text, a shade under each control, and a folder tab on each panel. The accent, ember, marks focus, checks, and the selection. The default button of a view is green, and a button with the class `danger` is red. Dark mode keeps the roles and lifts each color. The style guide of `tools/guide/` makes the theme (`src/themes/ember.css`), the pictures, and the checks from one spec, `tools/guide/spec.tcl`.

[Design: Ember](design.md) has the full guide of Ember: each widget in each state, its sizes, its rules, and the design tokens.

`-relief` in each theme:

- `classic` draws the six reliefs as Tk on X11 does. `raised` and `sunken` have a light side and a dark side, both shades of the background. `groove` and `ridge` are two lines in those shades. `solid` is one black line. `flat` has no border.
- In `modern`, a widget with square corners draws the reliefs as `classic` does, with the shades of its own background. These widgets are `frame`, `label`, `message`, `canvas`, `panedwindow`, `ttk::frame`, and `ttk::label`.
- In `modern`, a widget with round corners draws each relief but `flat` as one line in the border color of the theme. These widgets are `button`, `checkbutton`, `radiobutton`, `menubutton`, `labelframe`, `listbox`, `text`, and `ttk::labelframe`.

## ttk::style

`ttk::style` works as in `wish`, and each setting of a script becomes a CSS rule.

```tcl
ttk::style configure Accent.TButton -foreground white -background #2563eb -padding {12 6}
ttk::style map Accent.TButton -background {pressed #1e40af active #1d4ed8}
ttk::button .ok -text "Apply" -style Accent.TButton
```

These two commands act as these rules:

```css
TButton.Accent { color: white; background-color: #2563eb; padding: 6px 12px; }
TButton.Accent:active { background-color: #1e40af; }
TButton.Accent:hover { background-color: #1d4ed8; }
```

| Command | What it does in ztk |
|---|---|
| `configure STYLE ?-option VALUE ...?` | Adds a rule. `-foreground`, `-background`, `-fieldbackground`, `-bordercolor`, `-borderwidth`, `-relief`, `-padding`, `-margin`, `-tabmargins` and `-tabposition` (of `TNotebook`), `-font`, and `-indicatorcolor` change the look. Other options are stored for `lookup`. |
| `map STYLE -option {STATES VALUE ...}` | Adds one rule for each pair. The first pair that matches wins, as in Tk. |
| `lookup STYLE -option ?STATE? ?DEFAULT?` | Gives the value, as `wish` gives it. In the modern look, `-padding`, `-margin`, and `-tabmargins` give the value of the theme (see below). |
| `layout STYLE ?SPEC?` | Gives the layout of `wish`. A new layout is stored and has no effect on the look. |
| `element create`, `element names`, `element options` | As in `wish`: each theme has its own elements, and a layout finds an element in the current theme and then in its parents. An element made while the current theme is one that Tk does not have, such as `ember`, is an element of `default` too. Only an element of the type `image`, or a copy of one with `from`, changes the look, in a layout of the script. |
| `theme create NAME ?-parent P? ?-settings SCRIPT?` | Makes a theme with the look, the layouts, and the elements of its parent. |
| `theme names`, `theme use ?NAME?`, `theme settings NAME SCRIPT` | List, select, and set up themes: `clam`, `alt`, `default`, `classic`, and yours. |

### The space of the theme

A theme of Tk puts space in some places, so a script with little `-padx` and `-pady` of its own still has room. The modern look puts space in the same places, with the sizes of the spacing scale of its sheet (`--space-1` to `--space-5`: 2, 4, 8, 12, and 16 pixels):

| Place | CSS | `ttk::style` | Modern look |
|---|---|---|---|
| The tabs and the client area of a notebook, from its edge | `TNotebook { padding }` | `TNotebook -padding` | `8 4 8 8` |
| Around the row of tabs | `TNotebook::tabs { padding }` | `TNotebook -tabmargins` | `4 0` |
| The row of tabs under the client area | `TNotebook { flex-direction: column-reverse }` | `TNotebook -tabposition s` | |
| The tabs on the left edge, from the top | `TNotebook { flex-direction: row } TNotebook::tabs { flex-direction: column; justify-content: flex-start }` | `TNotebook -tabposition wn` | |
| The row of tabs centered, over the top edge of the client area | `TNotebook::tabs { justify-content: center; margin-bottom: -12px }` | | the macOS look |
| The page, from the edge of the client area | `TNotebook::client { padding }` | | 8, inside a border of 1 |
| Room for the focus ring of a button and a menu button | `TButton { margin }` | `TButton -margin` | `4 2` |
| The same for a check button and a radio button | `TCheckbutton { margin }` | `TCheckbutton -margin` | `2` |
| Around the text of a label | `TLabel { padding }` | `TLabel -padding` | `2` |
| The content of a label frame | `TLabelframe { padding }` | `TLabelframe -padding` | `8` |
| Room for the focus ring of a combobox | `TCombobox { margin }` | `TCombobox -margin` | `2` |
| The cells of a Treeview | `Treeview::item { padding }` | `Item -padding` | `8 4` |
| The headings of a Treeview | `Treeview::heading { padding }` | `Heading -padding` | `8 4` |

The classic widgets take their space from the same scale, and `cget` gives the value that the look draws when the script did not set the option:

| Widget | CSS | `-padx` | `-pady` | `-highlightthickness` |
|---|---|---|---|---|
| `button` | `Button { padding: var(--space-2) var(--space-4) }` | 12 | 4 | 2, the focus ring |
| `label` | no padding | 0 | 0 | 0 |
| `entry` | `Entry { padding: var(--space-2) var(--space-3) }` | | | 2, the focus line inside the border |
| `checkbutton`, `radiobutton` | `Checkbutton { padding: var(--space-1) }` | 2 | 2 | 2, the focus ring |
| `labelframe` | `Labelframe { padding: var(--space-3) var(--space-4) }` | 12 | 8 | 0 |

The margin of a button or a combobox is inside its window, as in Tk: the request size grows, and the widget is drawn inside it. In a flex container the margin stays outside, as flex places it. The values are in the order of Tk: left, top, right, bottom. The `classic` theme keeps the values of `wish`.

The style `.` is the root: `ttk::style configure . -font {Inter 12}` applies to each `ttk` widget. [Differences from Tk](differences.md#styles-and-themes) has the rules that differ from `wish`.
