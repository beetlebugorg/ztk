# Stylesheet reference

Each selector, property, and rule of the CSS of ztk. [Styling and themes](styling.md) is the lesson: read that page first if this is your first stylesheet. [`ztk::style`](commands/style.md) and [`ztk::class`](commands/class.md) are the commands.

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
| `:state(user1)`, `:state(!hover)` | Any state flag of Tk, and its negation. |
| `::indicator`, `::thumb`, `::trough`, `::slider`, `::tooltip`, `::placeholder` | A part of a widget. Each widget page names its parts. |
| `--name` and `var(--name)` | Variables. They inherit down the tree. The variables of one declaration can have up to 65,536 tokens in all: a longer value is not valid, and gives a line in `ztk::style diagnostics`. |
| `@media (prefers-color-scheme: dark)` | The dark scheme. |
| `@media (max-width: 600px)`, `(min-width: 601px)` | The width of the toplevel of the widget, in logical pixels. A resize of the window applies the rules again. Only `px` is a unit. |
| `@media (pointer: coarse)`, `(pointer: fine)` | A touch screen (`tk touchscreen`), or a mouse. |
| `@media … { @media … { } }` | Both conditions. Blocks can be 32 levels deep. A deeper block is left out, with a line in `ztk::style diagnostics`. |
| `@media (prefers-contrast: more)`, `(prefers-contrast: no-preference)` | The setting of more contrast of the system: Increase contrast on macOS, Increase contrast (Darker colors) on iOS, High contrast on Linux (the key `contrast` of the settings portal), and a contrast theme on Windows. The macOS theme gives the text full strength and makes the strokes and separators stronger. On Windows the variables `--system-canvas`, `--system-canvas-text`, `--system-highlight`, `--system-highlight-text`, `--system-link-text`, `--system-gray-text`, `--system-button-face`, and `--system-button-text` hold the colors of the contrast theme, and the Fluent theme draws with them: the text, the strokes, the dividers, the focus ring, and the thumbs in the color of the text. |
| `@media (prefers-reduced-transparency: reduce)`, `(… no-preference)` | The setting Reduce transparency of macOS and iOS, and Transparency effects off on Windows. |
| `@media (prefers-reduced-motion: reduce)`, `(… no-preference)` | The setting of less motion of the system. It follows the system after `ztk::animate reduce` too, which changes only the animations. |
| `@media (-ztk-scrollbars: always)`, `(-ztk-scrollbars: overlay)` | The scroll bars of the system always show, or show only while a view scrolls. On macOS it follows the setting "Show scroll bars" (`NSScroller.preferredScrollerStyle`), and it changes at once when the setting changes or a mouse comes or goes. The other systems give `overlay`. |

## Variables of the theme

A theme draws from variables of `:root`. A sheet can read them with `var()`, and set them. The two themes do not draw with the same ones:

| Variable | `ember` | `modern` |
|---|---|---|
| `--bg`, `--fg` | The window and the text | The same |
| `--muted` | The arrows of a combobox and a spinbox, and quiet text | The same |
| `--accent`, `--accent-fg` | A check, a selection, a progress bar, and the text on it | The same, and the default button |
| `--safe`, `--safe-fg` | The default button | |
| `--danger`, `--danger-fg` | A button with the class `danger` | |
| `--field` | The fill of a field and a list | `--field-bg` |
| `--line` | The borders | `--border` |
| `--focus` | The focus ring | `--focus-ring` |
| `--accent-hover` | | The accent under the mouse |
| `--radius` | | The corners |
| `--shadow` | | The shadows |

Ember also sets `--field-bg`, `--border`, `--focus-ring`, `--accent-hover`, and `--radius`, so a rule of yours with `var(--border)` has a color in both themes. A new value of one of these changes no widget of Ember. The start of [`ember.css`](../src/themes/ember.css) and of [`modern.css`](../src/themes/modern.css) lists all of them.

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

`ztk::style diagnostics` names each value that ztk does not support, and each value that has an effect only on an item of a flex or grid container when it matches a widget that is not one: a length in percent of a size or a margin, and a property of an item such as `flex-grow`, `order`, or `grid-column`.

Lengths in percent are supported in `font-size`, `border-radius`, `opacity`, `letter-spacing`, `line-height`, and the sizes, the margins, and the gaps of the flex and the grid layout.

### Colors, borders, and shadows

| Property | Values |
|---|---|
| `color` | A color. |
| `background` | A color or a `linear-gradient` of up to 8 colors, with stop positions in percent. A position in another unit counts as no position, and gives a diagnostic. |
| `opacity` | A number or a percent. |
| `border` | The width, the style, and the color. |
| `border-style` | `solid`, `dashed`, `dotted`, `double`, `none`, `hidden`, `inset`, `outset`, `groove`, `ridge`, and the Tk names `raised` and `sunken`. A box with round corners draws `dashed`, `dotted`, and `double` solid. |
| `border-radius` | The radius of the corners. |
| `corner-shape` | `round`. `squircle`: a superellipse of degree 4 in place of the arc, with the same radius, and a pill or a circle stays round. Ember sets it on each widget. `step ?LENGTH?`: stairs of LENGTH logical pixels, 2 by default, on the arc of the radius. A step is a whole count of device pixels, and each radius becomes a whole count of steps, so each pixel of a corner is full or empty. |
| `corner-flare` | A property of ztk, `R ?OFFSET?`: the bottom corners flare outward with a concave curve of radius R into the surface below, as a folder tab joins its page. The ring of a spread `box-shadow` and the side border follow the same curve. |
| `box-shadow` | A shadow. With `inset`, it falls inward from the inside edge and follows the round corners. |
| `outline`, `outline-offset` | A line outside the border, such as [the focus ring](#the-focus-ring). |
| `backdrop`, `backdrop-filter` | [Materials of the system](#materials-of-the-system). |
| `caret-color` | The color of the insert cursor. |
| `cursor` | The cursor of the mouse. |

### Text

| Property | Values |
|---|---|
| `font-family` | The name of a family. See [Fonts of the app](#fonts-of-the-app). |
| `font-size` | A length or a percent. |
| `font-weight` | A number from 100 to 900, `normal`, or `bold`. |
| `font-style` | `normal`, `italic`, or `oblique`. |
| `font-variant-numeric` | [The width of digits](#numbers-that-change). |
| `text-align` | The side of the text. |
| `text-overflow` | `clip`, the default, or `ellipsis`: a line of the text of a label, a button, a menu entry, a tab, or a cell that is wider than its box ends with an ellipsis in the box, at a character. |
| `text-decoration` | `none`, `underline`, `line-through`, or both: a line under or through the text of a label, a button, a menu entry, a tab, or a cell, in the color of the text. A Tk font with `underline` or `overstrike` draws the same lines. It does not inherit. |
| `letter-spacing` | `normal`, a length, or a percent of the font size: the space after each character. It inherits. |
| `line-height` | `normal`, a number that is a factor of the font size, a length, or a percent of the font size: the height of each line of a text, with the rest of the height half above and half below the glyphs. It inherits, and a number stays a factor in a child with another font size. |

The built-in Inter is a variable font, so it draws each `font-weight` from 100 to 900 as that weight. A family of the app's font files or of the system uses its face with the nearest weight. `font-style: italic` uses an italic face of the family. A face with no italic, such as the built-in Inter, gets a slant of 12 degrees, as a browser does. A fallback face that ztk draws gets the same slant. The glyphs that a font of the system draws, such as CJK text with no face of the app, stay upright.

### Size and place

| Property | Values |
|---|---|
| `padding` | The space inside the border. |
| `margin` | The space outside the border. [The space of the theme](#the-space-of-the-theme) says how each geometry manager counts it. |
| `min-width`, `min-height` | The least size. |
| `display` | `flex` and `grid` lay out the children of a container ([Flex layout](flex.md)). `none` hides a widget under each geometry manager: `pack`, `grid`, `place`, and a flex or grid container. The widget is not mapped and gets no space, and it shows again when the rule no longer matches. |
| `overflow` | Scrolls the children of a container ([Flex layout](flex.md)). |
| `width-hold` | [Numbers that change](#numbers-that-change). |

### Motion

| Property | Values |
|---|---|
| `translate` | `none`, `X`, or `X Y` in lengths. |
| `scale` | `none`, `S`, or `SX SY`, numbers or percents. |
| `rotate` | `none` or an angle in `deg`, `rad`, `grad`, or `turn`. |
| `transform` | `none` or a list of `translate()`, `translateX()`, `translateY()`, `scale()`, `scaleX()`, `scaleY()`, `rotate()`, `skew()`, `skewX()`, `skewY()`, and `matrix()`. |
| `transform-origin` | The center by default: keywords, lengths, and percents. |
| `transition`, `animation` | [Animation](animation.md). |
| `layout-animation` | `auto`, the default, or `none`. See below. |

`translate`, `scale`, `rotate`, `transform`, and `transform-origin` move the paint of the widget and its children, in the order of CSS: the translate, then about the origin the rotate, the scale, and the functions of `transform`. The layout, `winfo`, and the hit tests keep the place and the box of the geometry manager. A percentage in a translate, and the 3D functions, are not supported.

`layout-animation` moves a widget to its new place. When `pack`, `grid`, `place`, flex, or a notebook moves a widget that the last frame painted, the widget and its children go from the old place to the new place over 120 ms with an ease-out curve. `winfo` and the clicks see the new place at once. A new widget, a change of size, and a resize of the window by the user take effect at once. `ZTK_NO_ANIMATION=1` and the setting of the system for less motion (`ztk::animate reduce`) turn the moves off. `layout-animation: none` turns them off for a widget, and `auto`, the default, turns them on. The property does not inherit.

### Numbers that change

`font-variant-numeric` sets the width of the digits 0 to 9. With `tabular-nums`, each digit has the width of the widest digit, so a number of one length has one width and the text after it does not move. `proportional-nums` (or `normal`) keeps the width of each digit of the font. `auto`, the default, gives tabular digits to text that changes: the text of a `-textvariable`, a `-text` that the script changes after the widget shows, and the value of a progress bar, a spinbox, or a scale. A count, a timer, or a percentage needs no code in the app to keep its width. ztk gives each digit the width of the widest digit of the face and centers it in that width, so a font with no `tnum` feature gets tabular digits too. The property inherits.

`width-hold` keeps a width that changes back and forth. When the text of a widget changes (by the same rule as `auto` above) and its width shrinks less than 1 second after the last change of its width, the geometry managers (`pack`, `grid`, `place`, flex, and a notebook) keep the wider width. The width shrinks 1 second after the changes stop. So a number that goes 9, 10, 9 does not move the widgets next to it back and forth. A wider width shows at once. `winfo reqwidth` gives the measured width, as in Tk. `width-hold: none` turns the hold off, and `auto`, the default, turns it on. The property does not inherit.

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
| `lookup STYLE -option ?STATE? ?DEFAULT?` | Gives the value, as `wish` gives it. `-padding`, `-margin`, and `-tabmargins` give the value of the theme (see below). |
| `layout STYLE ?SPEC?` | Gives the layout of `wish`. A new layout is stored and has no effect on the look. |
| `element create`, `element names`, `element options` | As in `wish`: each theme has its own elements, and a layout finds an element in the current theme and then in its parents. An element made while the current theme is one that Tk does not have, such as `ember`, is an element of `default` too. Only an element of the type `image`, or a copy of one with `from`, changes the look, in a layout of the script. |
| `theme create NAME ?-parent P? ?-settings SCRIPT?` | Makes a theme with the look, the layouts, and the elements of its parent. |
| `theme names`, `theme use ?NAME?`, `theme settings NAME SCRIPT` | List, select, and set up themes: `clam`, `alt`, `default`, `classic`, and yours. |

### The space of the theme

A theme of Tk puts space in some places, so a script with little `-padx` and `-pady` of its own still has room. ztk puts space in the same places, with the sizes of the spacing scale of the theme (`--space-1` to `--space-5`). The scale of `modern` is 2, 4, 8, 12, and 16 pixels, and the scale of `ember` is 4, 8, 12, 16, and 24:

| Place | CSS | `ttk::style` | `modern` | `ember` |
|---|---|---|---|---|
| The tabs and the client area of a notebook, from its edge | `TNotebook { padding }` | `TNotebook -padding` | `8 4 8 8` | `0` |
| Around the row of tabs | `TNotebook::tabs { padding }` | `TNotebook -tabmargins` | `4 0` | `0` |
| The row of tabs under the client area | `TNotebook { flex-direction: column-reverse }` | `TNotebook -tabposition s` | | |
| The tabs on the left edge, from the top | `TNotebook { flex-direction: row } TNotebook::tabs { flex-direction: column; justify-content: flex-start }` | `TNotebook -tabposition wn` | | |
| The row of tabs centered, over the top edge of the client area | `TNotebook::tabs { justify-content: center; margin-bottom: -12px }` | | the macOS look | |
| The page, from the edge of the client area | `TNotebook::client { padding }` | | 8, inside a border of 1 | 12, inside a border of 1 |
| Room for the focus ring of a button and a menu button | `TButton { margin }` | `TButton -margin` | `4 2` | `0` |
| The same for a check button and a radio button | `TCheckbutton { margin }` | `TCheckbutton -margin` | `2` | `0` |
| Around the text of a label | `TLabel { padding }` | `TLabel -padding` | `2` | `4` |
| The content of a label frame | `TLabelframe { padding }` | `TLabelframe -padding` | `8` | `12` |
| Room for the focus ring of a combobox | `TCombobox { margin }` | `TCombobox -margin` | `2` | `0` |
| The cells of a Treeview | `Treeview::item { padding }` | `Item -padding` | `8 4` | `8 4` |
| The headings of a Treeview | `Treeview::heading { padding }` | `Heading -padding` | `8 4` | `8 4` |

The classic widgets take their space from the same scale, and `cget` gives the value that the look draws when the script did not set the option:

| Widget | Theme | `-padx` | `-pady` | `-highlightthickness` |
|---|---|---|---|---|
| `button` | both | 12 | 4 | 2, the focus ring |
| `label` | both | 0 | 0 | 0 |
| `entry` | `modern` | | | 2, the focus line inside the border |
| | `ember` | | | 1 |
| `checkbutton`, `radiobutton` | `modern` | 2 | 2 | 2, the focus ring |
| | `ember` | 4 | 4 | 2, the focus ring |
| `labelframe` | `modern` | 12 | 8 | 0 |
| | `ember` | 12 | 12 | 0 |

The margin of a button or a combobox is inside its window, as in Tk: the request size grows, and the widget is drawn inside it. In a flex container the margin stays outside, as flex places it. The values are in the order of Tk: left, top, right, bottom. The `classic` theme keeps the values of `wish`.

The style `.` is the root: `ttk::style configure . -font {Inter 12}` applies to each `ttk` widget. [Differences from Tk](differences.md#styles-and-themes) has the rules that differ from `wish`.
