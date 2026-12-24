# The themes

A theme is a CSS file. This folder has the style sheets that ship with ztk, and the build puts them into the program. To change how a widget looks, you usually change a file here and no Zig code.

## How it works

ztk stacks three sheets, and a later one wins:

1. `base.css`: the font and the text color of the window.
2. `modern.css`: the full look of each widget, light and dark.
3. One sheet over it. With the default theme that is `ember.css`. With the theme `modern` it is the sheet of the platform: `aqua-macos.css`, `fluent-windows.css`, or `modern-linux.css`.

So `ember.css` and the platform sheets have only what differs from `modern.css`.

When a script runs `ztk::style theme pixel`, `styleSetTheme` in [../style.zig](../style.zig) checks the name, and `App.setLook` in [../app.zig](../app.zig) removes the old sheets and adds `modern.css` and `pixel.css`. The next frame computes each style again.

The themes `classic`, `default`, `clam`, and `alt` copy Tk 8.6 on X11. They use `classic.css` and the `tk-*.css` files, with no `modern.css`.

## Where to look

| To change | Open |
|---|---|
| The size, the shape, or a state of a widget in all modern themes | `modern.css` |
| The default look | [tools/guide/spec.tcl](../../tools/guide/spec.tcl), which makes `ember.css` |
| The native look | `aqua-macos.css`, `fluent-windows.css`, `modern-linux.css` |
| A showcase theme | `pixel.css`, `mono.css`, `phosphor.css`, `blueprint.css`, `deck.css` |
| The Tk 8.6 look | `classic.css`, `tk-default.css`, `tk-clam.css`, `tk-alt.css` |
| The hand pointer over buttons on the web | `web-cursors.css` |
| The list of themes and their fonts | [themes.zig](themes.zig) |

To add a theme, write its CSS file and add one line to `list` in `themes.zig`. `ztk::style themes` and `ttk::style theme names` then have it. Add it to `docs/themes.md` and to the test of the names in `../tests/api.zig`.

## What to watch out for

- **Do not edit `ember.css`.** A tool writes it from the spec. Change the spec and run the tool ([tools/guide/README.md](../../tools/guide/README.md)).
- **Give a color a variable.** A theme sets its colors in `:root`, once for light and once for dark. A color written into a rule stays the same in the dark scheme.
- **Only a subset of CSS works.** A property that ztk does not support is dropped with a message, and the rest of the sheet still applies. For a sheet that you add with `ztk::style add`, `ztk::style diagnostics` lists the problems.
- **The numbers of the platform sheets are measured.** Each comment names the control or the resource that a value comes from. Keep that when you change one.
- **A selector such as `Button` also matches `TButton`.** The classic class is a base of the `ttk` class.
- **The unit tests start in the theme `modern`,** and an app starts in Ember. A change that you see in an app may not show in a test.

## Test it

```sh
tclsh tools/theme-contrast.tcl -v                 # the contrast of each color pair
zig build test -Dtest-filter="aqua look:"
zig build test -Dtest-filter="fluent look:"
```

Some tests compare a drawn picture with a file in `tests/golden/`. When a look changes on purpose, run the test with `ZTK_UPDATE_GOLDEN=1` and look at each new picture before you commit it.

## Read more

- [Themes](https://beetlebug.org/ztk/themes/): each theme with pictures, and how an app makes its own.
- [Stylesheet reference](https://beetlebug.org/ztk/stylesheet/): the selectors, the properties, and the order of the rules.
- [docs/dev/native-look.md](../../docs/dev/native-look.md): how the platform sheets are measured.
