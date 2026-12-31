# Canvas

The canvas has every item type of Tk 8.6: `arc`, `bitmap`, `image`, `line`, `oval`, `polygon`, `rectangle`, `text`, and `window`, with tags, bindings, scrolling, and `scale`. Only `postscript` is missing.

**Live:** the Canvas card of the [gallery](https://beetlebug.org/ztk/play/index.html?example=gallery), the [spreadsheet](https://beetlebug.org/ztk/play/index.html?example=spreadsheet), and [Vector](https://beetlebug.org/ztk/vector/app/), the sample app of the canvas.

![A sprint board with three sticky notes in yellow, blue, and green, and the text Drag a note](../site/shots/widget-canvas-light.png)

<!-- widget: canvas; shot: update -->
```tcl
wm title . "Sprint board"
canvas .c -highlightthickness 0
pack .c -fill both -expand 1
set x 16
foreach {text color} {"Fix the login bug" #fde68a "Write the release notes" #bfdbfe "Ship 1.2" #bbf7d0} {
    set tag note[incr n]
    .c create rectangle $x 48 [expr {$x + 100}] 128 -fill $color -outline {} -tags [list note $tag]
    .c create text [expr {$x + 10}] 58 -text $text -width 80 -anchor nw -fill #1f2937 -tags [list note $tag]
    incr x 112
}
.c create text 16 24 -text "Drag a note" -anchor w
.c bind note <Button-1> {
    set ::xy [list %x %y]
    set ::tag [lindex [%W gettags current] 1]
    %W raise $::tag
}
.c bind note <B1-Motion> {
    lassign $::xy x0 y0
    %W move $::tag [expr {%x - $x0}] [expr {%y - $y0}]
    set ::xy [list %x %y]
}
```

- `ztk::animate {.c tagOrId} -coords {...} -fill red -duration 300` moves items. See [Animation](../animation.md).
- Items that keep the default black of Tk draw with the text color of the theme, so they show in the dark scheme.
- A color of an item can be `#rrggbbaa`: the last two digits are the alpha, from `00` (clear) to `ff` (opaque). `-fill #ffffff40` draws a band of light that the items under it show through, and `ztk::animate {.c tag} -fill #ff000000` fades an item out.
- `-spans` of a text item gives parts of the text a style: `.c create text 20 20 -spans {{{Total: }} {42 font {Helvetica 18 bold} fill red}}`. Each span is a text, in braces of its own when it has a space, then `font`, `fill`, `underline`, and `baseline`. `-text` gives the joined text. `index`, `insert`, `dchars`, and `select` count its characters, and an insert gets the style of the character before it.
- `-along` of a text item draws the text along the path of another item: `.c create text 0 0 -text "On the curve" -along road -alongoffset 50%`. `-alongoffset` is the place on the path, `-alongalign none` keeps each glyph upright, and `-alongnormal` moves the text off the path. A change of the base item moves the text.
- `image create photo` reads PNG, GIF, PPM, JPEG, and WebP data from `-data` or a file in the folder of the script. It reads HEIC (HEIF), the photos of an iPhone, through the decoder of the system on macOS, iOS, Android 11 and later, and Windows with the HEIF Image Extensions and HEVC Video Extensions of the Microsoft Store, with the rotation of the photo applied. On Linux, on Windows with no such extensions, and on Android 10, a HEIC file is an error, unless ztk was built with `-Dheif`, which compiles in libheif and libde265 (LGPL-3.0) for these cases ([Dependencies](../references/dependencies.md)).
- `image create photo` reads SVG too, with a reader of ztk: the subset of icons, such as the images of Tablelist. It draws `rect`, `circle`, `ellipse`, `line`, `polyline`, `polygon`, and `path` (each command, with the curves and the arcs), with fills, strokes with their caps, joins, and dashes, opacity, `transform`, `viewBox`, and the properties of a `g`; gradients, text, masks, and filters are not drawn. `-format {svg -scale S}` sets the size, as Tk 9 has it, with `-dpi`, `-scaletowidth`, and `-scaletoheight` too. The size is the `width` and `height` of the file in px at 96 dpi, else its `viewBox`.

## Text along a path, and text with styles

The text follows the item `road`, and the second text has three spans:

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
canvas .c -width 320 -height 150
pack .c
.c create line "20 90 110 10 200 130 300 50" -tags road -smooth 1
.c create text "0 0" -text "Along the road"
.c itemconfigure 2 -along road
.c itemconfigure 2 -alongoffset 50%
.c create text "160 130" -text -
.c itemconfigure 3 -spans {{Total:} {{ 42 } font {Helvetica 18}} {items fill red underline 1}}
```

<!-- tab: Zig -->

```zig
const c = try ztk.Canvas.create(&ui, ui.root(), .{ .width = 320, .height = 150 });
try c.pack(.{});
_ = try c.widget.canvasCreateItem(.{ .kind = "line", .coords = "20 90 110 10 200 130 300 50", .tags = "road" });
try c.widget.canvasSetItem("road", "-smooth", "1");
const along = try c.widget.canvasCreateItem(.{ .kind = "text", .coords = "0 0", .text = "Along the road" });
try c.widget.canvasSetItem(along, "-along", "road");
try c.widget.canvasSetItem(along, "-alongoffset", "50%");
const styled = try c.widget.canvasCreateItem(.{ .kind = "text", .coords = "160 130", .text = "-" });
try c.widget.canvasSetItem(styled, "-spans", "{Total:} {{ 42 } font {Helvetica 18}} {items fill red underline 1}");
```

<!-- tab: Go -->

```go
c, _ := ztk.NewCanvas(ztk.Root(), ztk.CanvasOptions{Width: ztk.Ptr(320), Height: ztk.Ptr(150)})
c.Pack(ztk.Pack{})
c.CanvasCreateItem("line", "20 90 110 10 200 130 300 50", ztk.CanvasItem{Tags: ztk.Ptr("road")})
c.CanvasSetItem("road", "-smooth", "1")
along, _ := c.CanvasCreateItem("text", "0 0", ztk.CanvasItem{Text: ztk.Ptr("Along the road")})
c.CanvasSetItem(along, "-along", "road")
c.CanvasSetItem(along, "-alongoffset", "50%")
styled, _ := c.CanvasCreateItem("text", "160 130", ztk.CanvasItem{Text: ztk.Ptr("-")})
c.CanvasSetItem(styled, "-spans", "{Total:} {{ 42 } font {Helvetica 18}} {items fill red underline 1}")
```

<!-- tab: Rust -->

```rust
let c = ztk.canvas(&ztk.root(), CanvasOptions { width: Some(320), height: Some(150), ..Default::default() })?;
c.w.pack(Pack::default())?;
c.w.canvas_create_item("line", "20 90 110 10 200 130 300 50", CanvasItem { tags: Some("road".into()), ..Default::default() })?;
c.w.canvas_set_item("road", "-smooth", "1")?;
let along = c.w.canvas_create_item("text", "0 0", CanvasItem { text: Some("Along the road".into()), ..Default::default() })?;
c.w.canvas_set_item(&along, "-along", "road")?;
c.w.canvas_set_item(&along, "-alongoffset", "50%")?;
let styled = c.w.canvas_create_item("text", "160 130", CanvasItem { text: Some("-".into()), ..Default::default() })?;
c.w.canvas_set_item(&styled, "-spans", "{Total:} {{ 42 } font {Helvetica 18}} {items fill red underline 1}")?;
```

<!-- end tabs -->

## Guides and artboards

An artboard is a page under the items, and a guide is a line that points and boxes snap to. The guides draw in a layer with `-space screen`. This example makes a page with two guides, moves one of them, and takes away a third guide and a second page.

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
canvas .c -width 320 -height 200
pack .c
.c artboard create page -box {20 20 300 180}
.c artboard create draft -box {0 0 40 40}
.c create rectangle 40 40 120 90 -fill #bfdbfe
.c layer create marks -space screen
.c guide layer marks
set center [.c guide create -x 150]
.c guide configure $center -x 160
.c guide create -angle 45 -through {160 100}
set extra [.c guide create -y 60]
.c guide delete $extra
.c artboard delete draft
set guides [.c guide names]
set pages [.c artboard names]
```

<!-- tab: Zig -->

```zig
const c = (try ztk.Canvas.create(&ui, ui.root(), .{ .width = 320, .height = 200 })).widget;
try c.pack(.{});
try c.canvasArtboardCreate(.{ .name = "page", .box = "20 20 300 180" });
try c.canvasArtboardCreate(.{ .name = "draft", .box = "0 0 40 40" });
_ = try c.canvasCreateItem(.{ .kind = "rectangle", .coords = "40 40 120 90", .fill = "#bfdbfe" });
_ = try ui.call(&.{ .{ .str = c.path }, .{ .str = "layer" }, .{ .str = "create" }, .{ .str = "marks" }, .{ .str = "-space" }, .{ .str = "screen" } });
try c.canvasSetGuideLayer("marks");
const center = try c.canvasGuideCreate(.{ .x = 150 });
try c.canvasSetGuide(.{ .name = center, .x = 160 });
_ = try c.canvasGuideCreate(.{ .angle = 45, .through = "160 100" });
const extra = try c.canvasGuideCreate(.{ .y = 60 });
try c.canvasGuideDelete(extra);
try c.canvasArtboardDelete("draft");
const guides = try c.canvasGuideNames();
const pages = try c.canvasArtboardNames();
```

<!-- tab: Go -->

```go
c, _ := ztk.NewCanvas(ztk.Root(), ztk.CanvasOptions{Width: ztk.Ptr(320), Height: ztk.Ptr(200)})
c.Pack(ztk.Pack{})
c.CanvasArtboardCreate("page", ztk.CanvasArtboard{Box: ztk.Ptr("20 20 300 180")})
c.CanvasArtboardCreate("draft", ztk.CanvasArtboard{Box: ztk.Ptr("0 0 40 40")})
c.CanvasCreateItem("rectangle", "40 40 120 90", ztk.CanvasItem{Fill: ztk.Ptr("#bfdbfe")})
ztk.Eval(c.Path, "layer", "create", "marks", "-space", "screen")
c.CanvasSetGuideLayer("marks")
center, _ := c.CanvasGuideCreate(ztk.CanvasGuide{X: ztk.Ptr(150.0)})
c.CanvasSetGuide(center, ztk.CanvasSetGuide{X: ztk.Ptr(160.0)})
c.CanvasGuideCreate(ztk.CanvasGuide{Angle: ztk.Ptr(45.0), Through: ztk.Ptr("160 100")})
extra, _ := c.CanvasGuideCreate(ztk.CanvasGuide{Y: ztk.Ptr(60.0)})
c.CanvasGuideDelete(extra)
c.CanvasArtboardDelete("draft")
guides, _ := c.CanvasGuideNames()
pages, _ := c.CanvasArtboardNames()
```

<!-- tab: Rust -->

```rust
let c = ztk.canvas(&ztk.root(), CanvasOptions { width: Some(320), height: Some(200), ..Default::default() })?.w.clone();
c.pack(Pack::default())?;
c.canvas_artboard_create("page", CanvasArtboard { r#box: Some("20 20 300 180".into()), ..Default::default() })?;
c.canvas_artboard_create("draft", CanvasArtboard { r#box: Some("0 0 40 40".into()), ..Default::default() })?;
c.canvas_create_item("rectangle", "40 40 120 90", CanvasItem { fill: Some("#bfdbfe".into()), ..Default::default() })?;
ztk.eval(&[c.path.as_str(), "layer", "create", "marks", "-space", "screen"])?;
c.canvas_set_guide_layer("marks")?;
let center = c.canvas_guide_create(CanvasGuide { x: Some(150.0), ..Default::default() })?;
c.canvas_set_guide(&center, CanvasSetGuide { x: Some(160.0), ..Default::default() })?;
c.canvas_guide_create(CanvasGuide { angle: Some(45.0), through: Some("160 100".into()), ..Default::default() })?;
let extra = c.canvas_guide_create(CanvasGuide { y: Some(60.0), ..Default::default() })?;
c.canvas_guide_delete(&extra)?;
c.canvas_artboard_delete("draft")?;
let guides = c.canvas_guide_names()?;
let pages = c.canvas_artboard_names()?;
```

<!-- end tabs -->

## Groups

An item of the type `group` holds other items. `-parent` puts a new item into a group, and `group add` puts items into it later. `raise`, `lower`, and `delete` with the group act on all its items, and `pick -group` gives the group at a point. The reference has the rules in the subcommand `group` of [canvas](../reference/canvas.tcl).

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
canvas .c -width 200 -height 120
pack .c
set house [.c create group]
.c create rectangle 40 50 120 100 -fill beige -parent $house
.c create polygon 30 50 80 15 130 50 -fill brown -parent $house
.c create oval 100 20 160 80 -fill gold
.c raise $house
set top [.c pick 80 80 -group]
```

<!-- tab: Zig -->

```zig
const board = try ztk.Canvas.create(&ui, ui.root(), .{ .width = 200, .height = 120 });
try board.pack(.{});
const c = board.widget;
const house = try c.canvasCreateItem(.{ .kind = "group", .coords = "" });
_ = try c.canvasCreateItem(.{ .kind = "rectangle", .coords = "40 50 120 100", .fill = "beige", .parent = house });
_ = try c.canvasCreateItem(.{ .kind = "polygon", .coords = "30 50 80 15 130 50", .fill = "brown", .parent = house });
_ = try c.canvasCreateItem(.{ .kind = "oval", .coords = "100 20 160 80", .fill = "gold" });
try c.canvasRaise(house);
const top = try c.canvasPick(.{ .x = 80, .y = 80, .group = true });
```

<!-- tab: Go -->

```go
c, _ := ztk.NewCanvas(ztk.Root(), ztk.CanvasOptions{Width: ztk.Ptr(200), Height: ztk.Ptr(120)})
c.Pack(ztk.Pack{})
house, _ := c.CanvasCreateItem("group", "", ztk.CanvasItem{})
c.CanvasCreateItem("rectangle", "40 50 120 100", ztk.CanvasItem{Fill: ztk.Ptr("beige"), Parent: ztk.Ptr(house)})
c.CanvasCreateItem("polygon", "30 50 80 15 130 50", ztk.CanvasItem{Fill: ztk.Ptr("brown"), Parent: ztk.Ptr(house)})
c.CanvasCreateItem("oval", "100 20 160 80", ztk.CanvasItem{Fill: ztk.Ptr("gold")})
c.CanvasRaise(house)
top, _ := c.CanvasPick(80, 80, ztk.CanvasPick{Group: ztk.Ptr(true)})
```

<!-- tab: Rust -->

```rust
let board = ztk.canvas(&ztk.root(), CanvasOptions { width: Some(200), height: Some(120), ..Default::default() })?;
board.w.pack(Pack::default())?;
let c = &board.w;
let house = c.canvas_create_item("group", "", CanvasItem::default())?;
c.canvas_create_item("rectangle", "40 50 120 100", CanvasItem { fill: Some("beige".into()), parent: Some(house.clone()), ..Default::default() })?;
c.canvas_create_item("polygon", "30 50 80 15 130 50", CanvasItem { fill: Some("brown".into()), parent: Some(house.clone()), ..Default::default() })?;
c.canvas_create_item("oval", "100 20 160 80", CanvasItem { fill: Some("gold".into()), ..Default::default() })?;
c.canvas_raise(&house)?;
let top = c.canvas_pick(80.0, 80.0, CanvasPick { group: Some(true), ..Default::default() })?;
```

<!-- end tabs -->

`move`, `scale`, `rotate`, `-state`, and the bindings do not follow a group yet: use a tag of the items for them.

## Showcase: the spreadsheet

![A spreadsheet with a menu bar, a formula bar, number formats, and a grid of costs by quarter with totals and error cells](../site/shots/spreadsheet-light.png)

[`examples/spreadsheet.tcl`](../../examples/spreadsheet.tcl) has 10,000 rows on one canvas. It makes items only for the cells in view. Formulas such as `=sum(B2:B7)` are Tcl expressions, with recalculation and cycle errors. A scroll frame uses 0.75 ms of CPU time at the median.

## Showcase: the vector tool

[`examples/vector`](https://github.com/beetlebugorg/ztk/tree/main/examples/vector) is the sample app of the canvas: a drawing tool in a project of `ztcl init` shape, with a `main.tcl` that only starts it, a file of `lib/` for each part, and tests that run with no capability. It draws rectangles, ellipses, lines, polylines, polygons, freehand lines, and text. Points snap to the grid and to the edges and centers of the other shapes, with guides, and the rulers follow the zoom. It has handles that move, resize, and rotate, groups, undo, files, and export to SVG, PDF, and PNG. Its console runs Tcl in a child interpreter under `ztk::limit`.

<!-- app: vector; size: 960x680 -->

The items of the canvas are the drawing: the app keeps no copy of them. Its [README](https://github.com/beetlebugorg/ztk/blob/main/examples/vector/README.md) maps each feature to the API of the canvas, and to the file and the proc that use it: the layers, `-grid`, `snap`, `ztk::canvas select` and `rulers`, `history`, `changes`, and the exports. On the web, Open and Save keep the drawings in the storage of the browser.
