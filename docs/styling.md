# Styling and themes

Your script puts the widgets into the window, and a stylesheet sets their colors, fonts, and spaces. You need no sheet to begin: ztk draws each widget in its own look, Ember, in light and dark. When you want your own colors, you write a few lines of CSS. The script stays as it is.

This is the window of this page, first with no sheet and then with the one that you write here:

| With no sheet | With yours |
|---|---|
| ![A form with the title New trip in small letters, a red Delete button, and a green Save button with square corners](site/shots/trip-plain-light.png) | ![The same form with a large bold title, gray help text, round corners, and a teal Save button](site/shots/trip-light.png) |

Save the script as `trip.tcl`:

```tcl
ztk::style load trip.css
wm title . "New trip"
ttk::label .title -text "New trip"
ttk::label .hint -text "The harbor opens at 8."
ttk::entry .name -width 28
.name insert 0 "Annapolis to St. Michaels"
set tide 1
ttk::checkbutton .tide -text "Wait for the tide" -variable tide
ttk::button .delete -text "Delete"
ttk::button .save -text "Save" -default active
ztk::class .hint add quiet
ztk::class .delete add danger
grid .title -  -sticky w -padx 20 -pady {16 0}
grid .hint -   -sticky w -padx 20 -pady {0 12}
grid .name -   -sticky ew -padx 20
grid .tide -   -sticky w -padx 20 -pady 12
grid .delete .save -sticky ew -pady {0 20}
grid configure .delete -padx {20 6}
grid configure .save -padx {6 20}
grid columnconfigure . {0 1} -weight 1 -uniform half
```

Look at the two lines with `ztk::class`. They give a widget a name for the stylesheet, as `class="quiet"` does on the web. Ember has a rule for the name `danger`, so the Delete button is red already.

## Begin with the colors

Save this as `trip.css` in the same folder, and run `ztk trip.tcl`:

```css
:root { --accent: #0f766e; --safe: #0f766e; --focus: #0f766e; }
```

The Save button, the check, the selected text, and the line around the field that you type in are teal now. You named no widget. The theme draws each of them from a few variables, and `:root` is the place where they stand.

Each name stands for a use of the color. `--accent` marks what is selected, and `--safe` is the button that Return should press. In Ember these are two colors, so you set both. Another theme can draw with other names: [Variables of the theme](stylesheet.md#variables-of-the-theme) has a table.

## Look at it in the dark

Many people have a dark desktop, and your window follows it. Look at it before they do:

```sh
ztk --dark trip.tcl
```

The Save button is hard to read: dark letters on dark teal. In the dark, Ember changes each of its colors to a lighter one, but the three that you set are yours now, and they stay. So give them a light teal for the dark:

```css
@media (prefers-color-scheme: dark) {
  :root { --accent: #5eead4; --safe: #5eead4; --focus: #5eead4; }
}
```

![The form in the dark scheme: a black window, light text, and a light teal Save button with dark letters](site/shots/trip-dark.png)

A rule for this: **when you set a color, set it two times.** A color that you take from the theme, such as `var(--muted)`, needs no second one.

## Change one widget, or all of a kind

```css
#title { font-size: 24px; font-weight: 700; }
.quiet { color: var(--muted); }
Button { padding: 8px 16px; font-weight: 600; }
Button, Entry { border-radius: 10px; }
```

- `#title` is one widget: `.title` of the script.
- `.quiet` is each widget with that class.
- `Button` is each button, a `button` of Tk and a `ttk::button`. `TButton` is only the second kind.

Classes are the ones to use most. A window gets a second line of help later, and it needs only `ztk::class .more add quiet`.

A rule can also apply only for a moment, such as while the mouse is over a button:

```css
Button:hover { border-color: var(--fg); }
```

The line goes to its new color in 120 milliseconds, because the theme has a `transition` for each button. The states have the names of the web: `:hover`, `:active`, `:focus-visible`, `:disabled`, `:checked`, [and more](stylesheet.md#selectors).

## Make it fit a small window

```css
@media (max-width: 300px) {
  .quiet { display: none; }
}
```

The help text goes when the window is 300 pixels wide or less, and it comes back when there is room. A person cannot make the window that small yet, as ztk stops at the size that the widgets need. Allow it in the script:

```tcl
wm minsize . 260 200
```

Hide something here that does not make the window wide. If the window gets narrow because the rule hid its widest part, the rule no longer fits, the part comes back, and the two have no end that is right.

## Use the font of your brand

Put the font file beside the sheet, and give it a name:

```css
@font-face { font-family: "Brand"; src: url(fonts/brand.ttf); }
#title { font-family: "Brand"; }
```

ztk reads `.ttf` and `.otf` files. It does not read `.woff2`, the form that most web fonts come in, so ask for the other file. With no font of your own, Ember draws with Inter on each system, in each weight from 100 to 900.

## See a change at once

You save the sheet and want to see it, and a start of the program for each new color is slow. Bind a key while you work on the look:

```tcl
set sheet [ztk::style load trip.css]
bind . <F5> {
    ztk::style remove $sheet
    set sheet [ztk::style load trip.css]
    puts [ztk::style diagnostics $sheet]
}
```

This takes the place of the first line of the script. The window keeps what you typed in it.

## When a rule does nothing

A sheet with a mistake is no error. ztk leaves the bad part out, as a browser does, and draws the rest. So the window looks almost right, and you search. Print the faults first:

```tcl
puts [ztk::style diagnostics $sheet]
```

```text
{4 {unknown property colr}} {9 {bad value rde for color}}
```

Each part is a line of your sheet and what is wrong there. With nothing printed, each word of the sheet is right. Then it is one of these three:

- **The name fits no widget.** `Tbutton` is not `TButton`, and a rule for it changes nothing. `winfo class .save` prints the class of a widget, and `ztk::class .save` its style classes.
- **The variable is not there.** The theme `modern` has a `--shadow`, and Ember has none. A `box-shadow` with `var(--shadow)` then draws no shadow, and ztk prints no error.
- **The script sets another color.** `label .a -background red` stays red, whatever is in the sheet. An option of the script is stronger than each sheet, so old scripts keep their look. Remove the option, and the rule of the sheet applies. [The order of the rules](stylesheet.md#the-order-of-the-rules) has the whole list.

## Take another theme

You do not have to start from Ember. ztk has eight looks, and one line changes all of the window:

```tcl
ztk::style theme modern
```

`modern` has round corners and a blue accent, with the manners of Windows on Windows and of macOS on a Mac. `classic` is the gray of Tk on X11, for a script that should look as it always did. `pixel` looks like a console game of the 1980s. The page [Themes](themes.md) has a live window where you try all of them.

## If you have a script for Tk

`ttk::style configure` and `ttk::style map` work, and you do not need a sheet. ztk makes a CSS rule of each one:

```tcl
ttk::style configure Big.TButton -padding {20 10}
ttk::button .go -text "Go" -style Big.TButton
```

In a sheet, the style `Big.TButton` is the selector `TButton.Big`. A script can use both, and the sheet is the stronger one. [`ttk::style` in the reference](stylesheet.md#ttkstyle) lists the options that change the look.

## Go on from here

- [Stylesheet reference](stylesheet.md): each selector, property, and rule.
- [Flex layout](flex.md), when the sheet should also place the widgets.
- [Animation](animation.md), for a widget that moves.
- [Design: Ember](design.md): the look that you began with, and the reasons for it.
