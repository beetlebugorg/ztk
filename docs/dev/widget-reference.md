# The widget reference

The owner asked on 2026-12-02 for a reference page for each widget, in the form of a command page of ztcl such as `lsort`, with pictures that show how each option changes the widget (ztk#727). This note gives the form of the page and how the build makes the pictures. `reference/ttk-button/` is the first full page in this form. The other widgets follow in small PRs.

## The page

`tools/refdoc.tcl pages` renders each entry of `docs/reference/NAME.tcl` (the format: `docs/dev/reference-format.md` of ztcl). A widget entry (`kind widget`) has these sections, in this order:

1. The synopsis, the description, and the widget commands, as today.
2. The options: a table with the type, the default, and the database name of each option, and a section for each option with its values, its pictures, its examples, and its errors.
3. Bindings: the event sequences of the class tag, such as `<ButtonRelease-1>` on `TButton`, and what each one does.
4. Virtual events: the virtual events that the widget sends or handles, such as `<<Invoke>>`.
5. States: the state flags of a ttk widget, with a row of pictures of the widget in each state.
6. Returns, examples, errors, the differences from Tk, the facts, and the related commands, as today.

## The new words of an entry

| Word | In | Value |
|---|---|---|
| `look VALUES ?-with OPTIONS? ?-note TEXT?` | option | A row of pictures: the widget with each of VALUES for the option, and with OPTIONS for each picture, such as `-with {-text Save}`. |
| `look STATES ?-with OPTIONS? ?-note TEXT?` | command | A row of pictures of the widget in each state, for the section States. An empty item is the widget with no state flag. |
| `binding SEQUENCE SUMMARY` | command | A binding of the class tag. |
| `event NAME SUMMARY` | command | A virtual event of the widget. |
| `state FLAG SUMMARY` | command | A state flag of the widget. |

An option gets a `look` when its value changes the look or the layout of the widget: `-compound`, `-padding`, `-style`, `-width`, and the like. An option that changes no pixel of the widget at rest, such as `-command` or `-takefocus`, gets none, and so does an option whose pictures all look the same in the theme, such as `-default` and `-underline` of `ttk::button` in the modern theme.

## The pictures

The pictures come from the real widget at each build of the site, so they follow each change of the theme and of the widget code.

1. `tools/refdoc.tcl looks FILE` writes one line for each picture: the file name, the widget, the option, the value, and the options of `-with`.
2. `tools/ref-looks.tcl` makes each widget in a `ttk::frame` with a padding of 8 and saves it with `ztk::snapshot`, the CPU renderer that draws the same pixels on each platform. One headless ztk process draws all the pictures of a color scheme, at a scale of 2. `tools/site-prepare.tcl` runs it two times, with and without `--dark`.
3. The page has a `<picture>` for each value: the light picture in the `<img>`, and the dark one in a `<source>` for `prefers-color-scheme: dark`. `docs/site/kit/bb.js` switches the source when the reader picks a theme on the site.
4. The build gives each `<img>` its width and height in CSS pixels, half the size of the PNG, so the page keeps its layout while the pictures load (ztk#715). The pictures load lazily.

The pictures are build output and are not in git. The 28 pictures of `ttk::button` are drawn in under a second for each color scheme.

## Accessibility

- The alt text of each picture names the widget, the options of the row, and the value, such as "ttk::button with -text Save and -compound left". The value is also the visible caption under the picture.
- Each section of the page has a heading with an anchor, and each table has a header row (ztcl#1195 to ztcl#1197).
- The pictures add to the text and the tables: each fact of a picture is also in the text of the option.

## The coverage check

`tools/refdoc.tcl widgets FILE` writes each widget entry and the names of its options. `tools/ref-coverage.tcl` makes each widget and compares the names with `configure` of the widget: an option of the widget with no entry, or an entry of an option that the widget does not have, fails CI. A short name such as `-bd` needs no entry. All 36 widget entries pass today.

## The shared file

`tools/refdoc.tcl` is a copy of the file of ztcl (`tools/shared.sha256`). The new words and the commands `looks` and `widgets` go into ztcl first, and this PR then updates the hash of the file in `tools/shared.sha256`. In ztcl no entry has a `look`, so its pages do not change.

## The index page

A later PR adds `reference/widgets/`: a grid with a card for each widget, with its picture of the first `look` of the section States (or of `-text`), its summary, and a link to its page. The Widgets section of the sidebar gets a link to it. The menu entry and the section keep their place when the guide pages move to the Flight Manual.

## A live demo

The issue names a live demo where a reader changes an option as the next step. The playground of `play/` (the web build) can run a snippet that makes the widget and a `ttk::combobox` of the values of the option. That needs the web build on each reference page, so it waits for the static pages of all widgets.
