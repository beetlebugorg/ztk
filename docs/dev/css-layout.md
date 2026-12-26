# CSS layout: flexbox as a geometry manager

This note is the design of the third geometry manager of ztk, `flex`. It is beside `pack`, `grid`, and `place`. A script uses it in two ways: the Tcl command `flex`, and CSS rules with `display: flex`. CSS grid and media queries for the size of a window come later. This note says where they attach.

## The Tcl command

The command has the shape of `pack` and `grid`. The name `flex` is free: Tk has no command with the name, and no script, toy, or test of the repository has a proc with the name. A script that defines `proc flex` replaces the command for that script only.

```tcl
flex container .bar -direction row -gap 8 -padding {8 12} -align center
flex .bar.new .bar.open -shrink 0
flex .bar.space -grow 1
flex .bar.search -basis 160 -margin {0 0 0 8}
```

| Subcommand | What it does |
|---|---|
| `flex WINDOW ?WINDOW ...? ?-option value ...?` | The same as `flex configure`. |
| `flex configure WINDOW ... ?-option value ...?` | Makes each window a flex item of its parent, at the end of the list. |
| `flex container WINDOW ?-option value ...?` | Sets the options of the container. With no option it gives each option and its value. |
| `flex forget WINDOW ...` | Ends the management of each window. A CSS flex container does not manage the window again. |
| `flex info WINDOW` | Gives `-in` and the item options with their used values. |
| `flex slaves WINDOW`, `flex content WINDOW` | Gives the items of the container in list order. |
| `flex propagate WINDOW ?boolean?` | As `pack propagate`. |

The item options are `-grow`, `-shrink`, `-basis` (`auto` or a screen distance), `-align` (`auto`, `start`, `end`, `center`, `stretch`), `-order`, and `-margin` (one to four screen distances in the order of CSS: top, right, bottom, left).

The container options are `-direction` (`row`, `row-reverse`, `column`, `column-reverse`), `-wrap` (`nowrap`, `wrap`, `wrap-reverse`), `-justify` (`start`, `end`, `center`, `space-between`, `space-around`, `space-evenly`), `-align` (`stretch`, `start`, `end`, `center`), `-aligncontent` (the values of `-justify` and `stretch`), `-gap` (one or two screen distances: the row gap, then the column gap), and `-padding` (one to four screen distances, inside the border and the padding of the style).

An item is always a child of its container. `flex` has no `-in`, `-before`, or `-after`. `-order` changes the visual order.

## The CSS route

The same layout comes from a stylesheet with no layout call:

```css
Frame.toolbar { display: flex; gap: 8px; align-items: center; padding: 8px 12px; }
Frame.toolbar > .spacer { flex: 1; }
```

```tcl
frame .bar
ztk::class .bar add toolbar
```

A Tk class also works: `frame .bar -class Toolbar` matches the selector `Toolbar`.

These properties go in the subset of `src/css/parse.zig` and in the computed `Style`:

- Container: `display` (`flex`, and `block` for no flex), `flex-direction`, `flex-wrap`, `flex-flow`, `justify-content`, `align-items`, `align-content`, `gap`, `row-gap`, and `column-gap`. The existing `padding` is the padding of the container.
- Item: `flex` (`none`, `auto`, and `G S B`), `flex-grow`, `flex-shrink`, `flex-basis`, `align-self`, `order`, `margin` and its four sides, `width`, `height`, `min-width`, `min-height`, `max-width`, and `max-height`.

The values `flex-start` and `start`, and `flex-end` and `end`, are the same. No property of the set inherits.

### Precedence

1. A child that has a manager keeps it. An explicit `pack`, `grid`, `place`, or `flex` of a child wins over the CSS rule of its parent.
2. A container with `display: flex` in its style manages each child that has no manager, in the order of creation, and skips toplevels.
3. A container has one manager of its content, as in Tk. `pack` or `grid` of a child into a container that has only CSS items becomes the manager of the container. The CSS items then have no manager, and they are not mapped, as in Tk. A container that has an explicit `flex` item keeps the message of `wish`: `cannot use geometry manager pack inside .bar which already has slaves managed by flex`.
4. An option of the `flex` command wins over the CSS value of the same property, as a widget option wins over a stylesheet (docs/styling.md).
5. `flex forget` of a CSS item marks it, so that the CSS rule does not manage it again. A new `flex` of the window clears the mark.

## The algorithm

`src/flex_solve.zig` is a pure function: the sizes of the items and of the container go in, and one rectangle for each item comes out. It has no widget and no Tcl. It follows section 9 of CSS Flexible Box Layout Module Level 1, from the text of the specification:

1. Sort the items by `order`, stable (section 5.4).
2. The flex base size (9.2, step 3): the basis, or with `auto` the `width` or `height` of the main axis, or the requested size of the widget. The hypothetical main size is the base size clamped by the min and max sizes.
3. Collect the lines (9.3): with `nowrap` one line. With `wrap` a new line starts when the next outer hypothetical size and the gap do not fit.
4. Resolve the flexible lengths of each line (9.7): pick grow or shrink from the sum of the outer hypothetical sizes, freeze the inflexible items, then loop. Each pass divides the free space by the grow factors, or by the shrink factors scaled by the base size. It clamps each item, and it freezes the items of the min violations or of the max violations from the sign of the total violation. A sum of factors under 1 uses that fraction of the initial free space.
5. The cross size of each line (9.4): the largest outer hypothetical cross size. A single line of a container with a definite cross size gets that size. `align-content: stretch` divides the free cross space between the lines.
6. Stretch (9.4, step 11): an item with `align-self: stretch` and no `width` or `height` on the cross axis gets the cross size of its line, less its margins, clamped by its min and max.
7. Main axis alignment (9.5): `justify-content` over the free space of the line. With negative free space, `space-between` acts as `start`, and `space-around` and `space-evenly` act as `center`.
8. Cross axis alignment (9.6) with `align-self`, and the lines with `align-content`.
9. The `reverse` directions and `wrap-reverse` mirror the main or the cross axis.

The solver works in `f64` logical pixels. It rounds each edge to a whole pixel and gets each size from two rounded edges, so that two neighbor items have no gap and no overlap.

The automatic minimum size of CSS (section 4.5) is the min-content size. A widget of Tk has one requested size and no min-content size, so the default minimum is 0, as in CSS with `overflow: hidden`. An item does not shrink below its `min-width` or `min-height`. Use `-shrink 0` or `flex-shrink: 0` to keep the requested size.

`docs/references/css.md` gets a row for the specification. The code is new code from the text. It has no code of a browser or of a layout library.

## Fit with Tk

- The requested size of a widget (`winfo reqwidth`) is the content size of `flex-basis: auto`.
- The requested size of the container is the size of all items on one line, with the gaps, the margins, and the insets, as `pack` gives the size that the list needs. `flex propagate WINDOW 0` keeps the size of the container, and then a `wrap` container wraps at its own width.
- A resize of the container runs `arrange` again through the layout flag. Each item gets `<Configure>` from `setGeom`, as with `pack`.
- An item with a width or a height of 0 or less is not mapped, as with `pack`. An item outside the box of its container is not mapped, because a widget is clipped to its parent.
- A resize solves only the stale containers. Each change of an item, of its size, or of an option measures the container again and marks it stale. A container with the same size, insets, and map state makes no solve. The container keeps the memory of the solver, so a relayout allocates nothing. `docs/flex.md` has the numbers of `zig build bench -- flex` and `tclsh tools/flex-resize.tcl`.
- Each length is in logical pixels. The scale factor of the screen applies in the renderer, so a layout is the same at each scale.
- Right to left is not in this step. A later `direction: rtl` mirrors the main axis of a row, with the same code as `row-reverse`.

## Code

| File | Content |
|---|---|
| `src/flex_solve.zig` | The solver and its table tests. |
| `src/flex.zig` | The manager of `layout.zig`, the CSS adoption, and the command. |
| `src/style.zig`, `src/css/parse.zig` | The properties and their computed values. |
| `src/tests/flex.zig` | Headless tests of the command and of the CSS route. |
| `examples/flex-demo.tcl` | A toolbar, cards that wrap, and a page with a header, a footer, and three columns. |
| `docs/flex.md`, `docs/commands/flex.md` | The guide and the reference. |

## Later

- CSS grid: `display: grid` goes in the same `display` property. A `grid_solve.zig` beside `flex_solve.zig` has the track sizing of CSS Grid Layout Level 1. The manager of `flex.zig` then picks the solver from `display`. The `grid` command of Tk stays as it is.
- Media queries for a phone and a desktop: `css/parse.zig` has a `Media` struct with the color scheme and the platform. A `min-width` and `max-width` field there matches the size of the toplevel. A change of the size of a toplevel bumps the style generation when a sheet has such a rule, so the cascade runs again and the layout properties change. `@container` works the same way with the size of the nearest container (`App.containerCheck`, docs/styling.md).
