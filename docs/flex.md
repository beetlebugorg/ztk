# Flex layout

`flex` is a geometry manager beside `pack`, `grid`, and `place`. It lays out the children of a container in a row or a column, with the rules of the flexible box layout of CSS. Use the `flex` command in a script, or put `display: flex` in a stylesheet and make no layout call.

<!-- figure: flex-demo | A window with a toolbar of three buttons and a search field, a column of links on the left, six cards in two columns in the middle, a column of details on the right, and a footer | `examples/flex-demo.tcl`: a toolbar from the `flex` command, and a page with three columns and cards from the rules of `examples/flex-demo.css`. -->

<!-- figure: flex-demo-narrow | The same window, narrow: the six cards are in one column | The same window at 560 logical pixels wide: `ztk examples/flex-demo.tcl narrow`. The cards wrap to one card on each line. -->

## Pick a geometry manager

| Manager | Use it for |
|---|---|
| `pack` | A stack of widgets on the sides of a container, as in each Tk program. |
| `grid` | A form or a table: rows and columns that line up across the window. |
| `flex` | A toolbar, a list of cards that wraps, or a page of regions that grow and shrink. Spacing and alignment come from a stylesheet. |
| `place` | A widget at a fixed position or at a fraction of its container. |

One container has one manager for its content, as in Tk. Each container in a window can use a different manager.

## The command

<!-- widget: flex-toolbar; resize: 240x120-640x240; shot: update -->
```tcl
wm title . "Toolbar"
frame .bar
pack .bar -fill x
flex container .bar -gap 8 -padding 8 -align center
ttk::button .bar.new -text New
ttk::button .bar.open -text Open
frame .bar.space
ttk::entry .bar.find -width 12
flex .bar.new .bar.open -shrink 0
flex .bar.space -grow 1
flex .bar.find -basis 120
```

Drag the grip in the corner of the window, or use Narrow and Wide, to see the layout follow the size. The space grows, and the search field stays at the right end.

`flex container` sets the options of the container. `flex WINDOW` makes each window an item of its parent, at the end of the list. The space grows and pushes the search field to the right end. [`flex`](commands/flex.md) has each subcommand and option. `ztk::flex` is a second name of the same command.

## The CSS route

A container with `display: flex` in its style manages each child that has no manager. The order is the order of creation. To hide an item and keep its place, give it `display: none`, for example with a class: `ztk::class .bar.search add gone` and the rule `Frame.gone { display: none; }`. The item takes no space and no gap, and is not mapped. A removal of the class shows it again at its place.

<!-- widget: flex-cards; resize: 220x160-640x400; shot: update -->
```tcl
wm title . "Cards"
ztk::style add {
    Frame.cards { display: flex; flex-wrap: wrap; align-content: flex-start; gap: 8px; padding: 8px; }
    Frame.cards > Label { flex: 1 1 100px; padding: 12px; border: 1px solid var(--border); border-radius: 8px; }
}
frame .cards
ztk::class .cards add cards
pack .cards -fill both -expand 1
foreach name {Mercury Venus Earth Mars Jupiter Saturn} {
    label .cards.[string tolower $name] -text $name
}
```

Each label has a basis of 100 pixels and grows to fill its line. Three labels fit on one line of this window, so the six labels make two lines. Make the window narrow, and each label gets a line of its own.

A page with a header, a footer, and three columns is two flex containers:

<!-- widget: flex-page; resize: 240x180-640x400; shot: update -->
```tcl
wm title . "Page"
ztk::style add {
    Frame.page { display: flex; flex-direction: column; }
    Frame.page > Label { padding: 8px; background-color: var(--accent); color: var(--accent-fg); }
    Frame.middle { display: flex; flex: 1; gap: 8px; padding: 8px; }
    Frame.middle > Label { width: 80px; border: 1px solid var(--border); border-radius: 6px; }
    Frame.middle > Label.main { flex: 1; }
}
frame .page
ztk::class .page add page
pack .page -fill both -expand 1
label .page.head -text Header
frame .page.middle
ztk::class .page.middle add middle
label .page.middle.nav -text Nav
label .page.middle.main -text Content
ztk::class .page.middle.main add main
label .page.middle.side -text Side
label .page.foot -text Footer
```

### The properties

| Property | Values | On |
|---|---|---|
| `display` | `flex`, `grid` ([Grid](#grid)), `block` (no flex layout) | the container |
| `overflow`, `overflow-x`, `overflow-y` | `visible`, `hidden`, `clip`, `scroll`, `auto` ([Scroll](#scroll)) | the container |
| `display` | `none`: the item takes no space and is not mapped | an item |
| `flex-direction` | `row`, `row-reverse`, `column`, `column-reverse` | the container |
| `flex-wrap` | `nowrap`, `wrap`, `wrap-reverse` | the container |
| `flex-flow` | a direction and a wrap | the container |
| `justify-content` | `flex-start`, `flex-end`, `center`, `space-between`, `space-around`, `space-evenly` | the container |
| `align-items` | `stretch`, `flex-start`, `flex-end`, `center` | the container |
| `align-content` | `stretch` and the values of `justify-content` | the container |
| `gap`, `row-gap`, `column-gap` | lengths or percents | the container |
| `padding` | one to four lengths | the container |
| `flex` | `none`, `auto`, or `GROW SHRINK BASIS` | the item |
| `flex-grow`, `flex-shrink` | a number of 0 or more | the item |
| `flex-basis` | `auto`, a length, or a percent | the item |
| `align-self` | `auto` and the values of `align-items` | the item |
| `order` | an integer | the item |
| `margin`, `margin-top`, `margin-right`, `margin-bottom`, `margin-left` | lengths or percents | the item |
| `padding`, `padding-top`, `padding-right`, `padding-bottom`, `padding-left` | lengths or percents | the item |
| `width`, `height` | `auto`, a length, or a percent | the item |
| `min-width`, `min-height`, `max-width`, `max-height` | a length or a percent, or `none` for a max | the item |
| `aspect-ratio` | `auto`, or `WIDTH / HEIGHT` such as `16 / 9` ([The ratio of an item](#the-ratio-of-an-item)) | the item |

`start` is the same as `flex-start`, and `end` is the same as `flex-end`. No property of the table inherits. The lengths are `px`, `pt`, `em`, and `rem`. `width` and `height` apply only in a flex or a grid layout.

A percent is a part of the content box of the container: its size less its border, its padding, and the `-padding` of `flex container`. `width`, `min-width`, `max-width`, each margin, each padding of an item, and `column-gap` take the width. `height`, `min-height`, `max-height`, and `row-gap` take the height. `flex-basis` takes the size on the main axis. The requested size of the container counts a size in percent as `auto`, and a margin or a gap in percent as 0, as CSS does when the size of the box is not known yet. It counts a padding in percent at its size of the last layout, 0 before the first. A padding in percent applies only to an item of a flex or a grid container.

### The ratio of an item

`aspect-ratio` gives an item its size on one axis from its size on the other axis. It works in a flex and in a grid layout, as `width` and `height` do.

```css
Frame.video { aspect-ratio: 16 / 9; }
```

- In a column, a stretched item has the width of the column, and its height follows. In a row of one line, a stretched item has the height of the row, and its width follows. In a grid, the item has the width of its cell, and its height follows.
- With a `width` or a `height`, the other side follows it. With both, the ratio has no effect. An item that grows gets its other side from its new size, unless `align-self` stretches it.
- The container asks for the height of its items at its own width, so a picture in a column gets a higher container when the window gets wider.
- `min-width`, `min-height`, `max-width`, and `max-height` win over the ratio.
- The ratio is that of the box of the widget, with its border and its padding. The content of the item gives no minimum, as for the other sizes of ztk. Use `min-height` for an item with text.

### Precedence

1. A child that has a manager keeps it. An explicit `pack`, `grid`, `place`, or `flex` of a child wins over the rule of its parent.
2. `pack` or `grid` of a child into a container that has only CSS items becomes the manager of the container. The other children then have no manager and are not mapped, as in Tk.
3. An option of the `flex` command wins over the CSS value of the same property, as a widget option wins over a stylesheet.
4. `flex forget` keeps a child out of the CSS items. A new `flex` of the child adds it again.

## Sizes

- The requested size of a widget (`winfo reqwidth`) is its content size for `flex-basis: auto`.
- The requested size of the container puts each item on one line at its basis, with the gaps, the margins, and the padding. `flex: 1` has the basis 0, so such an item adds only its margins.
- The default minimum size of an item is 0, so an item can shrink below its requested size. Use `flex-shrink: 0`, `-shrink 0`, or a `min-width` to keep a size.
- A wrapping container gets its lines from its width, and its requested height is the height of those lines. The layout pass measures it again when its width is known, so its parent gives it the room of each line. In a column container the same is true of the height and the width. `flex propagate WINDOW 0` keeps a size that the script sets, as `pack propagate` does.
- An item that does not fit in the box of its container keeps its size, and it is not mapped.
- In a container that scrolls on its main axis, an item does not shrink below its content size, or below its `height` (or `width`) when that is smaller: the automatic minimum size of CSS. The items then go past the end of the box, and the container scrolls them.
- A resize of the container lays out the items again, and each item gets `<Configure>`.
- Each length is in logical pixels, so a layout is the same at each scale of the screen.

## Speed

A resize lays out only the containers whose size or content changed. A container with the same size, the same items, and the same options makes no solve, and the solve allocates no memory after the first one. An item whose rectangle is the same gets no paint and no `<Configure>`. An item outside the box of its container is not mapped, because a widget is clipped to its parent.

The benchmark makes the window of `bench/flex-resize.tcl`: rows of a toolbar, a column of links, and cards that wrap, nested three levels deep. Each card is a frame with two labels. The same widgets with `grid` are the comparison. The window gets a new size for each of 300 frames. The times are in ms.

`zig build bench -- flex` (ReleaseFast, headless, no CPU draw), 2026-11-29, Intel Core i7-6700K, load average 2.6 to 4.3 from other jobs:

| Widgets | Layout, flex: p50, p99, max | Layout, grid | Frame, flex | Frame, grid |
|---|---|---|---|---|
| 96 | 0.013, 0.020, 0.023 | 0.007, 0.013, 0.013 | 0.18, 0.48, 0.64 | 0.17, 0.44, 0.54 |
| 1,003 | 0.132, 0.198, 0.228 | 0.087, 0.149, 0.167 | 2.74, 3.71, 3.77 | 3.40, 5.20, 5.65 |
| 4,994 | 0.662, 1.147, 3.231 | 0.145, 0.287, 0.318 | 36.4, 43.6, 92.2 | 35.0, 41.3, 48.0 |

`tclsh tools/flex-resize.tcl` (ReleaseFast, a real X11 window on Xvfb with the CPU renderer), the same day and machine, load average 2.6. The frame time is `update` after `wm geometry`. The layout is the stage of `ZTK_FRAME_STATS`, p50 and p99:

| Widgets | Frame, flex: p50, p99, max | Frame, grid | Layout, flex | Layout, grid |
|---|---|---|---|---|
| 96 | 8.9, 18.2, 19.8 | 8.8, 13.1, 13.6 | 0.033, 0.078 | 0.018, 0.037 |
| 1,003 | 23.7, 36.7, 65.7 | 22.3, 40.2, 88.6 | 0.272, 0.567 | 0.206, 0.412 |
| 4,994, 10 frames | 72.0, 134.6, 134.6 | 67.7, 96.0, 96.0 | 0.871, 9.925 | 0.172, 4.847 |

The layout of 1,000 items is under 0.6 ms at p99 in both runs. The frame of a real window is the CPU draw and the copy to the X server, with the same time for flex and grid. On X11 with 5,000 widgets, the frame time grows during a long run with both managers (`FRAMES=60` gives a p50 near 290 ms), so the table has 10 frames. At 5,000 widgets the layout of flex costs more than the layout of grid. The wrap of the cards changes on most frames, and each stretched label gets a new width. Grid gives a size of 0 to the rows that do not fit, so their cards get no layout.

## Scroll

A container with `overflow-y: scroll` or `auto` (or `overflow-x` for a row) scrolls its items when they do not fit. The items move, and the layout of the items does not run again: a step of a scroll costs the move of the items and a paint.

<!-- widget: flex-scroll; resize: 220x160-480x400; shot: update -->
```tcl
wm title . "Scroll"
ztk::style add {
    Frame.list { display: flex; flex-direction: column; overflow-y: auto; gap: 4px; padding: 8px; }
    Frame.list > Label { padding: 10px; border: 1px solid var(--border); border-radius: 6px; }
}
frame .list
ztk::class .list add list
pack .list -fill both -expand 1
for {set i 1} {$i <= 40} {incr i} {
    label .list.row$i -text "Row $i" -anchor w
}
```

- `visible`, the default, is the clip of Tk: a child shows only in the box of its parent. `clip` is the same, and a shadow or a focus outline of an item does not go past the box. `hidden` also clips, and only a script scrolls the container. `scroll` and `auto` scroll with the wheel, a finger, and the keys.
- As in CSS, `visible` beside an axis that scrolls is `auto`, and `clip` beside it is `hidden`. `overflow` with two words sets the x axis, then the y axis.
- The wheel over an item with no binding of `<MouseWheel>` scrolls the first container from the item up that can move in that way: an inner container takes the wheel until it is at its end, and then its parent takes it. A step of the wheel is 48 logical pixels, with the ease of the other views; on Windows it is 16 pixels for each line of the wheel in the settings of the system (3 lines give 48). Shift with the wheel scrolls the x axis. The pixels of a touchpad move the content at once.
- On macOS a flick of a trackpad stays with the container or the widget where it began, until the fingers touch the trackpad again. At its end the container stretches softly under the fingers and springs back after the lift. With reduced motion it stops at the end.
- A finger drags the content, and it glides on after a fast lift.
- `Up`, `Down`, `Prior`, and `Next` with no binding scroll the container around the focus, or under the pointer when no widget has the focus: 48 pixels, or 90% of the box.
- When the focus goes to a widget in a container that scrolls, the container scrolls the widget into view. `flex see WINDOW` does the same from a script.
- `flex scroll WINDOW` gives the offsets of the container, x then y. `flex scroll WINDOW X Y` sets them; the next layout keeps them inside the content.
- A thin thumb in the color of the text of the container shows while it scrolls and for 0.9 seconds after, and then fades, as the overlay scrollbar of the theme does. It shows the place of the view. The pointer near the right or the bottom edge shows it too. A drag of the thumb scrolls the view. A press on that edge off the thumb puts the middle of the thumb under the pointer. The widget under the thumb gets no press.

## Grid

A container with `display: grid` puts its items in the cells of a grid. An item with `grid-column` or `grid-row` goes on those lines. The other items fill the free cells by rows, in the order of creation and then by `order`.

```css
Frame.form { display: grid; grid-template-columns: 120px 1fr 25%; gap: 8px 12px; }
```

| Property | Values |
|---|---|
| `grid-template-columns`, `grid-template-rows` | `none`, or tracks: a length, a percent, `Nfr`, `auto`, `minmax(MIN, MAX)`, or `fit-content(MAX)`, and `repeat(N, TRACK ...)` |
| `grid-template-areas` | strings of names, one for each row and one name or `.` for each column; each name covers a rectangle of cells |
| `grid-area` | the name of an area of `grid-template-areas` of the container |
| `grid-auto-flow` | `row` or `column`, and `dense`: the order in which the items with no line fill the cells |
| `justify-items`, `justify-self` | `start`, `end`, `center`, or `stretch` (the default): the place of a grid item across its cell on the row |
| `grid-auto-columns`, `grid-auto-rows` | tracks, as in a template, for the columns and the rows past the template, in turn |
| `gap`, `row-gap`, `column-gap` | lengths or percents |
| `grid-column`, `grid-row` | `START / END`, or `START` alone. Each part is a line number, a negative line number from the end, `span N`, or `auto` |
| `grid-column-start`, `grid-column-end`, `grid-row-start`, `grid-row-end` | a line number, a negative line number, `span N`, or `auto` |
| `align-items`, `align-self` | `stretch` (the default), `start`, `center`, `end`: the place in the height of the cell |

- A track in pixels has its size, and a track in percent takes its part of the content box. An `auto` track gets the largest item in it: its `width` or `height`, or its requested size, with its margins. The `fr` tracks share the space that is left, and an `fr` track never gets less than its largest item.
- `minmax(MIN, MAX)` has MIN as a length, a percent, or `auto`, and MAX as a length, a percent, `auto`, or `Nfr`. With an `fr` maximum, the track gets its share of the space and never less than MIN. With another maximum, the track has the size of its items between MIN and MAX.
- With no `fr` track on an axis, the `auto` tracks and the `minmax()` tracks share the space that is left, each up to its maximum, as `align-content: normal` stretches them in CSS.
- `fit-content(MAX)` has MAX as a length or a percent. The track has the size of its items up to MAX, and never less than the minimum of its items. It takes no share of the space that is left.
- With no `grid-template-columns`, the grid has one column. A line or a span of an item past the template adds columns. The tracks past the template are the tracks of `grid-auto-columns` and `grid-auto-rows` in turn, or `auto`.
- The items with lines on both axes go first. Then the items with a line on the rows go into the first free columns of their rows, and the grid gets more columns when the rows are full. Then the other items go into the first free cells after the last item, as in the sparse mode of `grid-auto-flow: row`. With `column`, the same steps fill the rows of each column, and with `dense`, each item goes into the first free cells from the start. A line before the first line is the first line. The last line that an item can name is line 1,001, and an item that ends past it is cut there. Items with no line can still add more rows.
- An item of more than one track adds the rest of its size to the `auto` tracks of its span.
- An item fills its cells and the gaps between them, less its margins, unless it has a `width` or a `height`.
- The requested size of the container is the tracks at the size of their items, with the gaps. A percent track counts as `auto` in it.
- `overflow` scrolls a grid as it scrolls a flex container.

`grid-template-columns: subgrid` (or `rows`) on a grid item that is a grid gives it the tracks and the gap of its parent across the lines it spans.

These parts of CSS grid are not in ztk, and each one gives a diagnostic: `grid-area` with lines, named lines, and `inline-grid`.

## Limits

These parts of CSS flexbox are not in ztk: `baseline` alignment, `margin: auto`, right-to-left rows, and the `min-content` minimum size outside a container that scrolls. A percent in `padding` gives a diagnostic. [Styling and themes](styling.md) has the other properties of the stylesheet, and media queries on the size of the window.
