# The canvas as the drawing of a vector app

ztk#808: the canvas gets layers, groups, transforms, paths with boolean operations, paint, effects, a view with zoom, snapping, and a history, for a vector app of the first class. Each script of the Tk canvas runs as before. This page has the state of the canvas today, the design, the API in Tcl, the export, and a plan of tickets.

## Names

| Name | Meaning |
|---|---|
| drawing | The layers, the groups, and the items of one canvas. WRITING.md gives the word "scene" to the quads of one frame, so this page does not use "scene" for the drawing. |
| Tk item | An item of a type of Tk: arc, bitmap, image, line, oval, polygon, rectangle, text, window. |
| new item | An item of a type that this design adds: `group`, `path`. |
| new option | An option that this design adds to an item type. |
| item space | The coordinates of an item as `coords` gives them, before its transform. |
| canvas space | The coordinates of Tk: the item space after the transform of the item and of each group above it. With no transform, item space and canvas space are equal. |
| slot | The index of an item in the arrays of the item store. |

## The compatibility rule

1. A script that uses no new item, no new option, and no new subcommand gets the same results, the same errors, and the same pixels as today.
2. The probes of ztk#853 (`tests/canvas/*.tcl` and their `.out` files) and `src/tests/canvas.zig` pass with no change at each ticket.
3. A new option of a Tk item type is an extension option. `create`, `itemconfigure ID -opt VALUE`, and `itemcget` accept it. The full list of `itemconfigure ID` has it only when the script set it on that item. A Tk script never sets one, so its lists are the same as in Tk. An abbreviation that matches a Tk option matches only Tk options, so an extension option never makes it ambiguous. `Opt.ext` in `canvas/items.zig` marks one, and `optIndex` in `canvas/create.zig` looks options up (ztk#1233).
4. No new subcommand has the name of a subcommand of Tk 9.1, and each new name is checked against the TIPs of the canvas. If a later version of Tk adds a subcommand with one of these names, the name of Tk wins and the ztk subcommand gets a new name. The new names are `artboard`, `bulk`, `changes`, `group`, `guide`, `history`, `layer`, `paint`, `path`, `pick`, `snap`, `svg`, `transform`, and `view`. `pdf` comes from ztk#1228.
5. Each new structure is allocated at its first use. The cost of each function for a canvas that uses none of it is in its section.

## Step 1: the state today

The facts come from ztk `origin/main` at 164c4dc5 (2026-12-05). The paths are in `src/canvas/` unless the row names another folder.

### The drawing

| Function of the issue | State | Facts |
|---|---|---|
| Item model | One heap allocation for each item, in one list in stacking order | `ItemT` at `canvas.zig:150`, `gpa.create(ItemT)` at `canvas.zig:639`. `Data.list` (bottom first) and `Data.ids` (a hash map of id to item) at `canvas.zig:198`. |
| Item types | The 9 types of Tk | `items.zig:14` |
| Groups | Absent | No group type. A tag is the one way to address a set of items (`tags.zig`). |
| Layers | Absent | One list for all items (`canvas.zig:200`). |
| Affine transform | Absent | `scale` changes the coordinates, and a text, image, bitmap, or window item moves its point only (`canvas.zig:1246`). `rotate` of Tk 9 turns the coordinates (`canvas.zig:1264`, `Spin` at `canvas.zig:1101`). Text `-angle` turns a text item around its anchor (`Turn` at `canvas.zig:2933`). |
| Bezier curves | Only the spline of Tk | `-smooth true` and `raw` of a line and a polygon (`smoothPoints` at `items.zig:772`). No path data. |
| Arcs | The arc item of Tk | `arcPoints` at `items.zig:634`. |
| Compound paths, fill rule | Absent | `path.zig:1` fills by the nonzero rule only. `postscript.zig:452` writes an even-odd fill for PostScript. |
| Boolean operations | Absent | |
| Gradients | Linear with 2 colors in the quad form only | `Quad` has `fill2` and a direction in `params` (`src/render/raster/raster.zig:27`). No canvas option uses it. No radial or conic form. |
| Patterns | The stipples of Tk only | `-stipple`, `-outlinestipple`, `-offset` (`stippleMask` at `canvas.zig:2200`). |
| Opacity of fill and stroke | By the color only | A color of an item can be `#rrggbbaa` (`parseTkAlpha` at `src/base/geom.zig:147`, used at `items.zig:356`). No opacity option. |
| Joins, caps, dashes | Yes | `Cap`, `Join` at `items.zig:20`, `Dash` at `items.zig:25`, `strokeInto` at `canvas.zig:2267`, `dashPieces` at `canvas.zig:2215`. No miter limit option. |
| Stroke place (center, inside, outside) | Center only | `strokeInto` puts half the width on each side. |
| Several fills and strokes | Absent | `Attr` has one fill and one outline (`items.zig:240`). |
| Clip, mask | Absent | The painter clips to the window only (`canvas.zig:3111`). |
| Blur, drop shadow | Absent for items | The quad kind `shadow` blurs a rounded box (`raster.zig:25`) for the widgets. |
| Blend modes | Absent | The renderers draw source-over only. |
| Styled spans | Absent | A text item has one font and one fill. |
| Text on a path | Absent | |
| Text as outlines | Absent in the canvas | `src/text/ttf.zig` reads `glyf` outlines and `outlineAt` (`ttf.zig:2`). No command gives them to a script. |
| Images with a transform and a crop | Absent | An image item is one quad for each run of equal pixels in a row (`canvas.zig:10`). |

### The view

| Function | State | Facts |
|---|---|---|
| Zoom | Absent | The view is an origin in canvas units (`Data.free_x`, `vx`, `vy` at `canvas.zig:198`). A script zooms with `scale` on the coordinates. |
| Pan | Yes | `xview`, `yview` (`canvas.zig:1816`), `scan` (`canvas.zig:1363`), and a drag of a finger when a scroll region is set (`pan` at `canvas.zig:3462`). |
| Wheel, pinch events | The events exist, with no zoom | `<<PinchBegan>>`, `<<PinchMoved>>`, `<<PinchEnded>>` with a scale (`src/gesture.zig:177`). |
| View box, origin at the bottom left | Absent | The y axis goes down, as in Tk. |
| Artboards | Absent | |
| Anti-aliasing at each zoom | Yes, from the coordinates at the time of the paint | `path.zig` has 4 sample lines in each row and 4 samples on each line (`path.zig:1`). A shape is a list of box quads, one for each run of equal coverage. |

### Speed and memory

| Function | State | Facts |
|---|---|---|
| Culling | A test of the box of each item at each paint | The loop of `paintCanvas` visits each item (`canvas.zig:3126`). |
| Cache of a shape | Yes, for each item | `ShapeCache` keeps the quads of the last paint by a hash of the inputs (`canvas.zig:140`, `Painter.item` at `canvas.zig:2413`). The hash runs for each item at each paint. |
| Tiles, cache of a layer | Absent | |
| Level of detail | An item under one device pixel is one box quad (ztk#1269). | |
| Spatial index | Absent | `pick` (`canvas.zig:1910`), `closest` (`canvas.zig:812`), and `overlaps` (`canvas.zig:834`) test each item. |
| Display order | An array of pointers | `raise` and `lower` rebuild the list (`restack` at `canvas.zig:1479`), or move the items between two places for one item (`restackOne` at `canvas.zig:1519`). `indexOf` is a linear search (`canvas.zig:740`). `delete` removes from the array with a linear search (`canvas.zig:669`). |
| Tags | A list of strings in each item | `hasTag` compares each string (`canvas.zig:187`). A tag search visits each item (`matching` at `canvas.zig:713`). An id search uses the hash map. |
| Memory of one item | About 1,300 bytes for a rectangle after ticket A4 (1,530 before) | `ItemT` has `Attr` (`items.zig:240`) with 3 dash patterns of 16 floats, 15 slices, and 12 optional colors, and `vals` has one slice for each option of the type. A count of the fields gives about 1 KiB for `ItemT` and its `vals` before the coordinates. Measured: about 1,530 bytes for a rectangle with a fill and no outline (`canvas-scale`, and the test "canvas: the bytes of one rectangle"). |
| GPU drawing | One instanced draw for each frame | `vulkan.zig:1`: each quad is one instance. A quad has 160 bytes (`raster.zig:27`). The scene is built again at each frame. |
| Bulk create | Absent | One `create` for each item. |
| Bench | 10,000 to 1,000,000 items | `canvas-10000-scroll` and `canvas-drag`, and `canvas-scale` (ticket A2) in `bench/bench.zig`. The numbers are below. |

#### The numbers of today

`zig build bench -- canvas` (ticket A2) on an Apple M1 with 16 GB, in ReleaseFast with the headless backend and no CPU draw, on 2026-12-05. A canvas of 800 by 600 holds N rectangles of 8 by 8 on a grid of 1,000 columns, 10 points apart. Each time but the first is the median of 6 to 40 runs, in ms. A pan, a zoom, and a change include the frame after them; the two `find` searches have no frame.

| N | Create and first frame | Bytes of one item | Pan | Zoom (`scale all`) | Change one item | `find closest` | `find overlapping` |
|---|---|---|---|---|---|---|---|
| 10,000 | 26 | 1,546 | 0.83 | 1.0 | 0.62 | 0.55 | 0.46 |
| 100,000 | 138 | 1,533 | 13.2 | 13.8 | 12.7 | 15.1 | 12.7 |
| 1,000,000 | 1,442 | 1,526 | 128 | 132 | 127 | 171 | 128 |

After ticket A4 (the slots, the pool of coordinates, and the text cache of text items only), the same run gives 1,362, 1,322, and 1,296 bytes for each item, and 23, 123, and 1,238 ms for the create. The other times do not change: they depend on the scans of A6 to A8. Most of the bytes left are `Attr` (696) and the option texts (368 for a rectangle), which ticket A5 shares between equal items.

After ticket A5 (the shared styles), the same run gives 259, 232, and 209 bytes for each item, and 13, 129, and 1,260 ms for the create. An item keeps a pointer to its style. The 128 bytes of the target then need a smaller record of the item (168 bytes) and a smaller draw (147 bytes for each rectangle in Debug).

After ztk#1351, the record of an item is 72 bytes: the fields of a text, an image, a bitmap, or a window are in a record of their own, the tags are a pointer to a list that the items with the same tags share, the coordinates and the cached paint have 32-bit counts, and the store finds the slot of an item from its address. The same run gives 170, 145, and 121 bytes for each item, with the same times.

Each function grows with N, also the ones that touch one item or a small part of the view: the paint tests the box of each item, and the searches test each item. A frame at 1,000,000 items takes about 130 ms, so 60 frames a second stops near 100,000 items. The tickets A4 to A8 lower these numbers, and A10 puts limits on them.

### The tools of an editor

| Function | State | Facts |
|---|---|---|
| Hit test on the true shape | Yes, with no transform | `itemDist` (`canvas.zig:861`) and the halo of `-closeenough` (`pick` at `canvas.zig:1910`). |
| Lock | `-state disabled` only | A disabled item is not picked (`canvas.zig:1922`). |
| Pick through groups | Absent | No groups. |
| Selection handles, snapping, guides, rulers, marquee | Absent | No helper in `src/library/`. |
| Undo and redo | Absent | No history in `src/canvas/`. |
| Change event for each item | Absent | |
| Animation of items | Yes | `ztk::animate` on items (`animateItems` at `canvas.zig:3346`). |

### In and out

| Function | State | Facts |
|---|---|---|
| SVG import | For photo images only | `src/base/svg.zig` reads `g`, the shapes, `path` with curves and arcs, and `transform`, into a photo. No gradients, text, masks, or filters. |
| SVG export | Absent | |
| PDF export | Open | ztk#1228 (`CANVAS pdf`, beta.11) and ztk#181. `ztcl::pdf` has `rect`, `line`, `text`, `image`, and `place`. It has no path, transform, opacity, gradient, or clip (ztcl `docs/modules/pdf.md`). |
| PostScript | Yes, for the Tk items | `postscript.zig` (703 lines). |
| PNG, JPEG | Through a photo | `CANVAS image PHOTO` of Tk 9 (`toPhoto` at `canvas.zig:2968`). The pixels follow ztk#798. |
| SVG DOM on the web | Absent | ztcl#1272 and ztcl#1278 are open. |
| Tklib code | Plotchart runs | `tests/famous-apps.sh:48` runs the Plotchart demos. The diagrams, `canvas::zoom`, and the crosshair have no test. |

## The design

### The item store

The store keeps the items in arrays. This change is first, because each later function adds data to an item, and the goal of 1,000,000 items sets the form of that data.

- **Core record.** One record of 64 bytes for each slot: the id, the type, the state, the flags, the layer, the parent group, the order key, the style, the offset and the count of the coordinates, the tag set, the box in canvas space as 4 `f32`, and the index of the extension record (0 for none).
- **Coordinates.** One pool of `f64` for all items. An item has an offset and a count in it. A change of the count moves the item to the end of the pool. A compaction runs when the free part passes one half.
- **Styles.** The parsed options (`Attr`) and the option texts are interned: items with equal options share one style. A change of an option of one item makes a new style or finds an equal one by a hash. A rectangle of a common style costs 4 bytes for its style.
- **Ids.** Ids stay in the order of creation and are never used again, as in Tk. A map of id to slot is an array of `u32` indexed by id minus the first id of the canvas, with a hash map for the ids after a large gap.
- **Extension record.** The data of the new options of one item: the transform, the paint lists, the effects, the along-a-path data. A Tk item has none.
- **Caches.** The text cache and the shape cache stay, in a side table by slot, filled at the first paint.

The target is 128 bytes or less for a rectangle with a shared style: 64 for the core record, 32 for its coordinates, 4 for its id map entry, and about 24 for its entry in the spatial index. Ticket A2 measures the size of today, and ticket A4 checks the target with a test.

Cost for a canvas with no new function: none in behavior. The memory of each item goes down.

### The display order

Each item has a key of 64 bits. The keys follow the depth-first order of the drawing: the layers from the bottom, the Tk order inside a layer, and each group before its children. Keys have gaps between them.

- A raise or a lower of one item gives it a key between its new neighbors. With no gap, the keys of its layer are given again with even gaps.
- An ordered tree of (key, slot) for each layer gives the neighbor of an item in O(log n). `find above`, `find below`, and `raise TAG above REF` use it.
- `find all` and the other searches give their result in key order.
- A raise of a group gives new keys to the group and to each item under it. The cost is the size of the group.

Cost for a canvas with no new function: none in behavior. `raise` and `lower` of one item go from O(n) to O(log n).

### The tag index

- Each tag text has a number. The tag set of an item is an interned list of these numbers, so items with equal tags share one set.
- An index gives, for each tag, the slots that have it.
- `withtag TAG` reads the index and sorts the slots by key. An expression with `&&` starts from the smallest list. An expression with `!` or `||` at the top visits each item, as today.
- `all` and `current` keep their meaning.

Cost for a canvas with no new function: none in behavior.

### The spatial index

A loose quadtree holds the box in canvas space of each item that has a box. A change of the coordinates, the transform, or the width of an item moves its entry. The paint, `pick`, `find closest`, `find overlapping`, `find enclosed`, and `snap` read candidates from it and test each candidate as today. The result is sorted by key, so the order is the same as the linear search.

Cost for a canvas with no new function: none in behavior. A canvas with fewer than 512 items keeps the linear search, so a small canvas allocates no tree.

#### The cost of the true shape

`find overlapping`, `find enclosed`, and `find closest` test the shape of an item as Tk does, and not only its box (`hitshape.zig`, #2502). A search on curves takes more time for that. The numbers are the times of one call in microseconds, from two runs with 10,000 items in a canvas of 800x600, before and after the change:

| Search | Before | After |
|---|---|---|
| `closest`, arcs | 612 to 637 | 28 |
| `closest`, lines | 30 to 32 | 18 to 27 |
| `closest`, smooth lines | 15 to 19 | 26 to 27 |
| `overlapping` 5x5, arcs | 7 | 16 |
| `overlapping` 5x5, smooth lines | 12 to 13 | 68 to 72 |
| `enclosed` 60x60, arcs | 21 to 24 | 140 to 142 |
| `enclosed` 60x60, lines | 30 to 34 | 48 to 51 |
| `enclosed` 60x60, smooth lines | 33 to 34 | 118 to 122 |
| Mouse motion, smooth lines | 9 to 10 | 14 to 15 |

A choice: the right answer is worth at most 0.14 ms in one search, so there is no fast path for curves. The times are the medians of 5 rounds of `time {.c find ...}` in `ztk --headless`, a ReleaseFast build, on an Intel Xeon at 2.30 GHz with 4 CPUs in a cloud container, 2026-12-22.

### Bulk forms

`CANVAS bulk create TYPE COORDS ?-stride N? ?option value ...?` creates one item for each N numbers of COORDS with the same options, and gives the first and the last id. `CANVAS bulk configure IDS ?option LIST ...?` sets one value of each list on each item. Both run with no Tcl work for each item.

### Transforms

**New option** `-transform {a b c d e f}` on each item type, in the order of SVG: x' = a*x + c*y + e, y' = b*x + d*y + f. The empty value is the identity. The transform maps item space to the space of the parent (a group or the canvas).

**New subcommand** `CANVAS transform`:

| Subcommand | Description |
|---|---|
| `CANVAS transform TAGORID ?MATRIX?` | Gives or sets the transform of the first match, or sets it on each match. |
| `CANVAS transform TAGORID translate DX DY` | Multiplies the transform of each match, in the space of its parent. |
| `CANVAS transform TAGORID rotate ANGLE ?X Y?` | The same, with a turn around X Y in canvas space. |
| `CANVAS transform TAGORID scale SX ?SY? ?X Y?` | The same, with a scale around X Y. |
| `CANVAS transform TAGORID skew AX AY ?X Y?` | The same, with a skew in degrees. |
| `CANVAS transform TAGORID canvas` | Gives the full matrix from item space to canvas space. |
| `CANVAS transform TAGORID map X Y ?X Y ...?` | Maps points from item space to canvas space. `unmap` maps back. |

The old commands with a transform:

| Command | With a transform |
|---|---|
| `coords` | Gives and sets item space, as stored. |
| `bbox` | The box in canvas space of the item after its transform and the transforms of its groups. |
| `move` | An item with no transform: the coordinates change, as in Tk. An item with a transform: the translation of its transform changes, so the item moves by DX DY in canvas space. |
| `scale`, `rotate` | An item with no transform: the coordinates change, as in Tk and Tk 9. An item with a transform: the operation multiplies into the transform. |
| `find`, `pick`, `bind` | The point goes to item space through the inverse transform, and the halo scales by the inverse scale of the transform. A transform with no inverse gives no hit. |
| `itemconfigure` | `-transform` is an extension option (rule 3). |
| `postscript` | `gsave`, `concat` of the matrix, the item, `grestore`. |
| `delete`, `tags` | No change. |

Renderer: the painter maps each point of a shape by the full matrix before `path.fill`, which works in device pixels (`path.zig:1`). A rectangle or an oval with a turn or a skew goes through `path.zig` in place of one box quad. A text, image, or bitmap item samples its glyph or image under the matrix, as `turnedImage` does for `-angle` today (`canvas.zig:2806`). The width of a stroke follows the matrix (see `-strokescale` under the view).

Cost: an item with no `-transform` has no extension record, and the painter uses the code of today.

### Groups

**New item** `group`: `CANVAS create group ?option value ...?`. A group has no coordinates. It has an id, tags, a state, a transform, an opacity, a blend mode, and a clip or a mask.

**New subcommand** `CANVAS group`:

| Subcommand | Description |
|---|---|
| `CANVAS group add GROUP TAGORID ?-above REF? ?-below REF?` | Moves each match into GROUP, at the top or next to REF. The items keep their place in canvas space: the transform of each one changes by the inverse of the transform of GROUP. |
| `CANVAS group remove TAGORID` | Moves each match up into the parent of its group, above the group, and keeps its place in canvas space. |
| `CANVAS group ungroup GROUP` | Moves the children of GROUP into its parent at its place, and deletes GROUP. |
| `CANVAS group children GROUP` | The children in display order. |
| `CANVAS group parent TAGORID` | The group of the first match, or empty for the top of a layer. |
| `CANVAS group descendants GROUP` | Each item under GROUP in display order. |

The option `-parent GROUP` of `create` puts a new item in a group.

The old commands with a group:

| Command | With a group |
|---|---|
| `find all`, `find withtag` | A group is an item: it is in the result, before its children. `find withtag T` gives only the items that have the tag T. A tag of a group does not go to its children. |
| `find above`, `find below` | The neighbor in the depth-first display order. |
| `find closest`, `find overlapping`, `find enclosed` | The leaves, as today. A group has no shape and is never a result of these. The new `CANVAS pick X Y -group` gives the top group in place of the leaf. |
| `bbox` | The union of the boxes of the children in canvas space, clipped by the clip of the group. An empty group has no box. |
| `raise`, `lower` | The order is local to a parent. `raise A` puts A at the top of its parent. `raise A above B` puts A above the child of A's parent that is B or that holds B. When B is not under A's parent, A goes into the parent of B above B. A group moves with its subtree. |
| `move` | Changes the translation of the transform of the group. The coordinates of the children stay. |
| `scale`, `rotate` | Multiply into the transform of the group. |
| `coords` | A group has no coordinates: the result is empty, and a set is an error. |
| `itemconfigure` | The options of a group only. A tag that matches a group and a rectangle gives an error for an option of one type, as two Tk types do today. |
| `delete` | Deletes the group and each item under it. `group ungroup` keeps the children. |
| `type` | `group`. |
| `-state` | `hidden` hides the subtree. `disabled` makes the subtree not pickable. A child with its own state keeps it under a `normal` group. |
| `bind` | The event goes to the leaf, as in Tk: `current` is the leaf. After the bindings of the leaf, the bindings of each group above it run, from the inner group out. `break` in a binding stops the rest. |
| `postscript` | `gsave`, the transform, the clip, the children, `grestore`. An opacity or a blend below 1 or other than `normal` gives an image of the group from the CPU renderer. |
| `dchars`, `insert`, `index`, `icursor`, `select`, `focus` | No text: an error, as for a rectangle. |

B3 (ztk#1243) has the tree and the commands in `src/canvas/groups.zig`. Its choices:

- The parent of an item is in a side table of the canvas (id to id), because the record of an item is at its limit of 72 bytes. The table is empty for a canvas with no item in a group.
- The display order of `order.zig` is the depth-first order, so an item and its subtree are one run of it. A binary search finds the end of a run. No code recurses over the tree. Groups hold each other for at most 1,000 levels (`groups.max_levels`), and a command that needs more is an error before any change. The limit bounds the walks from an item to the top.
- A match of `group add`, `group remove`, `layer set`, or a `raise` with a reference that is under another match moves with that one and stays in its group. `raise` with no reference moves each match in its own group.
- `group add` with a cycle is an error before any item moves. REF can be any item under GROUP: the child of GROUP that is REF or holds it counts.
- A group and its subtree are in one layer. `layer set` moves an item out of its group.
- `-parent` is an option of `create` and `bulk create`, and `itemconfigure` does not have it.
- The items keep their coordinates in each `group` command, because a group has no transform before B4. Until then `transform` with a group is an error, `move`, `scale`, and `rotate` do not change a group, and `-state` is stored and not inherited.
- The new kind of `changes` is `group`, and `history get` has `{group ID OLD NEW}`. `layer set` of an item in a group gives `layer` and `group`, and both records. Each record of the history also has the group of its item and the sibling just below it, before the step and after it. An undo puts the states of the items back, and then builds the tree of the whole canvas in one pass and makes the order from it (`tree` in `src/canvas/history.zig`). A group of a step goes to the top of the canvas when changes with no record made its place too deep.

Renderer: the paint walks the drawing in key order with a stack of transforms. A group with an opacity, a blend mode, or a mask paints its subtree into an offscreen image (see compositing), and draws that image. A group with a clip only clips its children by coverage, with no offscreen image.

Cost: a canvas with no item in a group has an empty table for the parents, and its item records have no new field. The commands that follow the tree test the count of that table first. The paint has no test of it: it goes through the display order and draws nothing for a group item.

### Layers

Layers are no items: they have no id and no tags, so `find` and the tag search never give a layer.

**New subcommand** `CANVAS layer`:

| Subcommand | Description |
|---|---|
| `CANVAS layer create NAME ?-above L? ?-below L? ?option value ...?` | A new layer, at the top by default. It becomes the current layer. |
| `CANVAS layer configure NAME ?option value ...?` | `-visible`, `-locked` (ztk#1245); `-opacity` and `-blend` come with B7, `-space canvas\|screen` (ztk#1266), and `-cache on\|off` later. |
| `CANVAS layer cget NAME option` | |
| `CANVAS layer names` | The layers from the bottom. |
| `CANVAS layer move NAME above\|below OTHER` | |
| `CANVAS layer rename NAME NEW` | |
| `CANVAS layer delete NAME ?-into OTHER?` | Deletes the layer and its items, or moves its items into OTHER. |
| `CANVAS layer current ?NAME?` | The layer of new items. |
| `CANVAS layer of TAGORID` | The layer of the first match. |
| `CANVAS layer items NAME` | The items of the layer in display order. |
| `CANVAS layer set TAGORID NAME` | Moves each match to the top of the layer NAME. |

A canvas has one layer, `default`, from its creation. It has no allocation until a second layer exists. The display order of Tk is the order inside one layer.

The old commands with layers:

| Command | With layers |
|---|---|
| `find all`, `find above`, `find below` | The display order: the layers from the bottom, then the order inside each layer. |
| `raise`, `lower` with no reference | The top or the bottom of the layer of each item. |
| `raise A above B` with B in another layer | A moves into the layer of B. |
| An item in a layer with `-visible 0` | It is hidden for each command, as with `-state hidden`. |
| An item in a layer with `-locked 1` | It is not picked and gets no events, as with `-state disabled`, and it draws as `normal`. `find` gives it. |
| `postscript` | Each visible layer in order. |

`-space screen` makes a layer that the view does not zoom or pan, for the marks and the guides of an editor (see the view). Built in ztk#1266: the items of a screen layer paint each frame after the retained node, so they draw over the items of the canvas layers whatever the place of their layer, and the hit tests try them first.

Cost: none until `layer create`.

### Compositing

An opacity of a group or a layer, a blend mode, a mask, a blur, and a shadow need the pixels of a subtree before they mix with the pixels under it. The renderers draw quads only, and each renderer draws the `image` kind from the RGBA page of the atlas (`raster.zig:25`). So:

1. The CPU renderer (`src/render/cpu.zig`) rasterizes the quads of the subtree into an RGBA image.
2. The image goes to an offscreen page: a new set of RGBA pages next to the atlas, with a size of 1024 texels like the atlas (`src/text/atlas.zig:37`). Ticket B6 adds these pages to each renderer.
3. The paint draws one `image` quad with the opacity in `params`.
4. A blend mode other than `normal` needs the pixels under the group. The paint rasterizes the layer below the group in the box of the group, mixes the two on the CPU, and draws the result.

The images stay in a cache by the key of the subtree, so a group that does not change costs one quad for each frame.

Cost: none for a canvas with no opacity, blend, mask, blur, or shadow.

### Paths

**New item** `path`: `CANVAS create path PATHDATA ?option value ...?`. PATHDATA is the path data of SVG: `M L H V C S Q T A Z` and their relative forms. More than one `M` makes a compound path.

| Option | Description |
|---|---|
| `-fill`, `-outline`, `-width`, `-dash`, `-dashoffset`, `-capstyle`, `-joinstyle`, `-state`, `-tags` | As a polygon of Tk, with their active and disabled forms. |
| `-fillrule nonzero\|evenodd` | The fill rule. |
| `-miterlimit N` | The limit of a miter join. |
| `-d PATHDATA` | The path data as text. |

The old commands with a path:

| Command | With a path |
|---|---|
| `coords` | The numbers of the path data in order. An `A` command gives its end point only: its radii and flags are in `-d`. A set of a list with the same count keeps the commands and changes the numbers. |
| `move` | Moves each point. |
| `scale` | Scales each point and the radii of each `A`. With SX not equal to SY, an `A` turns into cubic curves. |
| `rotate` | Turns each point and the axis angle of each `A`. |
| `bbox` | The box of the curves and the stroke. |
| `find closest`, `pick` | The distance to the flattened outline, and inside by the fill rule. |
| `index`, `insert`, `dchars` | An index is a point of the path, as for a polygon. |
| `postscript` | `moveto`, `lineto`, `curveto`, `closepath`, then `fill` or `eofill`. |

**New subcommand** `CANVAS path`:

| Subcommand | Description |
|---|---|
| `CANVAS path unite\|subtract\|intersect\|exclude TAGORID ?-keep? ?option value ...?` | A boolean operation on the matches in display order (`subtract`: the bottom item minus the others). It creates a new path item with the options of the bottom item and gives its id. Without `-keep`, it deletes the inputs. |
| `CANVAS path outline TAGORID` | A new path of the outline of the stroke of each match. |
| `CANVAS path flatten TAGORID ?TOLERANCE?` | Gives the path data with lines only. |
| `CANVAS path reverse TAGORID` | |
| `CANVAS path data TAGORID ?-canvas?` | The path data of a path, a polygon, a line, a rectangle, an oval, or an arc, in item space or in canvas space. |
| `CANVAS path fromtext TAGORID` | A new path of the glyph outlines of a text item (`ttf.zig` `outlineAt`). |
| `CANVAS path point TAGORID T` | The point and the direction at the length fraction T of the path. |

The boolean operations keep the curves. The algorithm:

1. Find each crossing of two segments. A crossing of two curves comes from a subdivision of both until the two boxes are below a tolerance, then a step of Newton on the parameters.
2. Split each segment at its crossings.
3. Give each piece the winding number of the other path at its middle point, and keep the pieces that the operation selects.
4. Join the kept pieces into closed contours.

The code is new. `docs/references/` gets the papers that the implementer reads.

The implementation (C3 and C4, ztk#1250 and ztk#1251) finds the crossings on chords of the curves, not on the curves. `src/draw/crossings.zig` puts the chords on a grid of whole numbers and splits them until they meet only at their ends, so each later test is exact and the pieces always join. A chord keeps its curve and its range of the parameter. `src/draw/boolean.zig` finds the winding number of each path at both sides of a piece, joins the pieces with two different answers into contours, and turns the pieces of one curve in a row back into one part of that curve. A step of Newton then gives the exact crossing of two curves. The chords of a curve are within 0.002% of the geometric mean of the size of that curve and the size of the drawing. An item that the grid loses gives an error. A long sliver thinner than that, between two curves with nearly the same course, goes away, and a whole subpath of an item stays. The first winding numbers of each connected part come from one ray, and a walk around each vertex gives the others. The pairs, the cuts, and the sides count for the compute limit. The new item is in the space of the bottom item and keeps its `-transform`. A result with no area gives no item.

Renderer: the path flattens to lines at a tolerance of a quarter of a device pixel after the transform, then goes to `path.fill`. Ticket C1 adds the even-odd rule to `path.zig` (it has nonzero only, `path.zig:4`).

Cost: none for a canvas with no path item. A polygon keeps the nonzero rule of today.

### Paint

**New subcommand** `CANVAS paint` makes named paints:

| Subcommand | Description |
|---|---|
| `CANVAS paint create NAME -type linear -from {X Y} -to {X Y} -stops {OFFSET COLOR ...}` | A linear gradient. |
| `CANVAS paint create NAME -type radial -center {X Y} -radius R ?-focus {X Y}? -stops {...}` | A radial gradient. |
| `CANVAS paint create NAME -type conic -center {X Y} -angle A -stops {...}` | A conic gradient. |
| `CANVAS paint create NAME -type pattern -image PHOTO ?-size {W H}?` | A pattern of a photo. `-items TAGORID` makes a pattern of items, drawn once into an image. |
| `CANVAS paint configure NAME ...`, `cget`, `names`, `delete NAME` | |

Each paint has `-units item|canvas` (the box of the item, or canvas space), `-spread pad|repeat|reflect`, and `-transform MATRIX`.

**New options** on each shape (rectangle, oval, arc, polygon, line, path, text):

| Option | Description |
|---|---|
| `-fills LIST` | The fills from the bottom. Each one is a dictionary: `paint` (a color or a paint name), `opacity`, `blend`. When set, it replaces `-fill` for the drawing. `itemcget -fill` gives the text of `-fill` as before. |
| `-strokes LIST` | The strokes from the bottom: `paint`, `opacity`, `blend`, `width`, `align center\|inside\|outside`, `cap`, `join`, `miterlimit`, `dash`, `dashoffset`. When set, it replaces `-outline` (or `-fill` of a line) for the drawing. |
| `-opacity N` | The opacity of the item. |
| `-fillopacity N`, `-strokeopacity N` | The opacity of `-fill` and of `-outline` (a line: of `-fill`). |
| `-strokealign center\|inside\|outside` | The place of the one stroke of Tk. |
| `-miterlimit N` | |

The old commands with paint: `itemcget` and `itemconfigure` of the Tk options keep their values. `-state active` and `disabled` choose the Tk colors, and the paint lists stay. `postscript` writes a gradient with `shfill` of PostScript level 3, and a pattern as an image under a clip. Deleting a paint in use makes its items draw with `-fill`.

Renderer:

- A gradient or a pattern is one quad kind, `paint`, in `raster.zig` and in each shader. The color ramp of a gradient is one row of 256 texels in an offscreen page. `params` has the type and the geometry, and `uv` points to the ramp row. A run of coverage from `path.fill` stays one quad: the shader reads the ramp at each pixel.
- An inside stroke is the stroke of twice the width, multiplied by the coverage of the fill. An outside stroke is the same with the coverage of the space outside the fill. `path.zig` gets a fill of two shapes with an operation on the coverage.
- Several fills and strokes paint in order, each through the shape cache.

Cost: none for an item with no new option. The quad form keeps its 160 bytes, and the shaders get one more branch.

### Effects

| Option | On | Description |
|---|---|---|
| `-clip TAGORID` | item, group | The shape of the first match clips the item. The clip item does not draw by itself while it is a clip. `find` gives it. `delete` of it removes the clip. |
| `-mask TAGORID` | item, group | The pixels of the match are the alpha of the item. `-masktype alpha\|luminance`. |
| `-blur R` | item, group | A Gaussian blur of radius R in canvas units. |
| `-shadow {DX DY BLUR COLOR}` | item, group | A drop shadow. |
| `-blend MODE` | item, group, layer | `normal`, `multiply`, `screen`, `overlay`, `darken`, `lighten`, `color-dodge`, `color-burn`, `hard-light`, `soft-light`, `difference`, `exclusion`, `hue`, `saturation`, `color`, `luminosity`. |

`bbox` includes the blur and the shadow. `find closest` uses the shape with no effect. A clip cuts the hit test of the item. Renderer: see compositing. A clip is a coverage operation with no offscreen image.

Cost: none for an item with no effect.

### Text

| Function | API | Old commands |
|---|---|---|
| Styled spans | Extension option `-spans {{TEXT ?font F? ?fill C? ?underline B? ?baseline OFFSET?} ...}` on a text item. When set, `-text` is the joined text, and `itemcget -text` gives it. | `index`, `insert`, `dchars`, `select`, and the cursor count the characters of the joined text. An insert gets the style of the character before it. |
| Text on a path | `-along` (below) on a text item. Each glyph sits on the path. | `bbox` is the box of the placed glyphs. `index @x,y` finds the nearest glyph. |
| Text as outlines | `CANVAS path fromtext TAGORID` | The text item stays. The script deletes it if it wants. |

### Along a path

One function places an item, a group, or a text along a path. Text on a path, a brush, and a pattern along a path are uses of it.

| Option | Description |
|---|---|
| `-along TAGORID` | The base line: a path, a line, a polygon, an arc, an oval, or a rectangle. An empty value turns it off. |
| `-alongmode place\|repeat\|bend` | `place`: one copy at the offset. `repeat`: copies with a spacing. `bend`: the outline of the item follows the curve (a brush). |
| `-alongoffset D` | The start, in canvas units, or `N%` of the length. |
| `-alongspacing D` | The step of `repeat`. |
| `-alongalign none\|tangent` | The turn of each copy. |
| `-alongnormal D` | A distance from the path, on its normal. |
| `-alongprofile {T S ...}` | Pairs of a fraction of the length and a scale. The scale of each copy, or the width of a bend, follows the profile. |

A text item with `-along` places each glyph, with `place` as its mode. A change of the coordinates or the transform of the base line marks each item along it, so the next paint places them again. The base line keeps a list of the items along it in its extension record.

The old commands: `coords` gives the coordinates of the item as stored. `bbox`, `find`, and `pick` use the placed copies. `move` moves the item in the coordinates of the path: the offset along the path changes by the projection of DX DY on the tangent. `postscript` writes each copy.

Renderer: `place` and `repeat` paint the item once into its shape cache in item space and paint the cached shape with one more transform for each copy. `bend` maps each flattened point of the item outline by the frame of the path at its x, then fills.

Cost: none for an item with no `-along`.

### Images

| Option | Description |
|---|---|
| `-transform` | As for each item. The pixels sample under the matrix, bilinear, as `turnedImage` does. |
| `-crop {X Y W H}` | The part of the image in image pixels. |

### The view

| Widget option | Description |
|---|---|
| `-zoom N` | The scale from canvas units to logical pixels. Default 1. |
| `-yorigin top\|bottom` | `bottom` makes y go up. Default `top`. |
| `-grid {DX ?DY? ?X0 Y0?}` | A grid for `snap`. It does not draw. |

**New subcommand** `CANVAS view`:

| Subcommand | Description |
|---|---|
| `CANVAS view zoom ?FACTOR ?X Y??` | Gives the zoom, or multiplies it around the window point X Y. |
| `CANVAS view box ?X0 Y0 X1 Y1?` | Gives the part of the canvas in the window, or sets the view to show the box. |
| `CANVAS view center X Y` | |
| `CANVAS view map X Y` | Window to canvas. `CANVAS view unmap X Y`: canvas to window. |
| `CANVAS view bind ?-wheel B? ?-pinch B? ?-drag BUTTON?` | Turns on the default bindings of zoom with the wheel and the pinch, and of pan with the drag of BUTTON. |

The old commands with a zoom: `canvasx` and `canvasy` divide by the zoom. `xview`, `yview`, the scroll region, and the scroll commands work in canvas units: the window shows a part of the scroll region of the width of the window divided by the zoom. `%x` and `%y` of an event stay window pixels, as in Tk. `bbox` and `coords` stay in canvas units. The width of a stroke scales with the zoom, as in SVG. The extension option `-strokescale 0` keeps the width in logical pixels at each zoom, for the marks of an editor.

`-yorigin bottom` changes the sign of y between canvas units and the window. `canvasy`, `view map`, and the paint follow it. A text, an image, and a bitmap stay upright.

**Artboards.** `CANVAS artboard create NAME -box {X0 Y0 X1 Y1}` or `-size A4|A3|A5|Letter|Legal|{W H} ?-origin {X Y}? ?-orientation portrait|landscape?`, with `-fill` and `-visible BOOL` (no `-clip`: an item belongs to no artboard). `configure`, `cget`, `names`, `delete`, and `at X Y` (the artboard under a point). An artboard draws under the layers. It has no id, and `find` never gives it. The export commands take `-artboard NAME`.

**Zoom levels.** A zoom of the view tessellates at a level, as the zoom of a chart or a map does, and scales between paints (ztk#1265, `paintCanvas` in `src/canvas/canvas.zig`):

1. The level is the zoom of the last paint of the items (`Retained.zoom`). While the zoom moves, the retained paint draws with the scale from the level to the zoom, from 1/√2 to √2. Past it, the items paint at the zoom, which is the new level.
2. The items paint at the device scale times the zoom into the node of the retained paint (the node that a pan moves), and the node has a scale, the zoom over the level, as well as its move. A renderer applies the scale of a node to the quads and the mesh points of the node, as it applies the move (`Scene.resolve`, the node table of Vulkan).
3. A zoom inside the scale of the level, and a pan, change the node: no item paints and no shape tessellates. The paint covers the view and half a view on each side, so a zoom out by up to √2 still has the edges.
4. At rest (no change of the zoom for 150 ms, `rest_us`), the items paint at the zoom, so the frame at rest is the same as a first paint at that zoom, in the order of the items.
5. A stroke width scales with the zoom, so the triangles of a scaled mesh are the shape at that zoom. The band of the anti-aliasing of an edge scales with them, up to √2 times one pixel, until the paint at rest.
6. Text, images, and bitmaps do not scale in a node: a glyph is the texels of the atlas at one size. While the zoom moves, their items paint each frame at the zoom, outside the node and over it, in their order (`Retained.loose` has their quads, which the scaled node leaves out). An item with `-strokescale 0` (ztk#1266) paints the same way, as its width does not scale.
7. The width of a stroke of an odd width in logical pixels moves by half a logical pixel, as in Tk: at a zoom, half a pixel of the window.

`bench/canvas-pan.tcl` with 100,000 items (half polylines, half polygons) on a Raspberry Pi 5, ReleaseFast, `ztk --headless` (the CPU renderer), 2026-12-08: a step of 5% of `view zoom` takes a median of 4.9 ms a frame (8.2 ms with a gradient fill), where a step of `scale all` takes 95 ms (99 ms); the frame at rest takes 9.1 ms (12.5 ms).

**Level of detail.** At a zoom below 1, an item whose box (`bbox`) is under one device pixel on both sides paints one box quad, with no mesh and no shaped text (ztk#1269, `Painter.speck` and `src/canvas/lod.zig`):

1. The quad is the whole device pixel at the center of the box. A quad of the size of the item does not work: the renderers give a box under one pixel more coverage than its area (13 times for a side of 1/8 of a pixel).
2. A rectangle and an oval have the color of their outline, or of the fill when they have no outline: the paint of their outline is at least one device pixel wide, so it covers the fill. The outline of a polygon, an arc, and a path gets thin with the zoom, so their color is a mix of the fill and the outline by the area of each. The alpha is the alpha of the color times the area that the item covers, at most the area of the box. The box alone gives a thin diagonal line far too much color.
3. The area of a rectangle and an oval is the shape with its outline, also with no fill, because the paint of their outline is at least one device pixel wide. A polygon, an arc, and a path have the area inside their points, and the outer half of their outline. A line, and another shape with no fill, has its length times its width.
4. A text has a sixth of its box, the share that glyphs cover.
5. An image, a bitmap, a picture, a window, and an item with a stipple, `-fills`, or `-strokes` paint as at any size.

`bench/canvas-lod.tcl` times the frames of such a view.

**The tile cache.** The paint of a layer with `-cache on` goes through tiles. The default is `off`, so a script turns the cache on for each layer:

1. A tile is 256 by 256 device pixels at one zoom, in an offscreen page.
2. The CPU renderer rasterizes the leaves of the layer that meet the tile, from the spatial index, in key order.
3. A frame draws one `image` quad for each visible tile. A pan reuses the tiles and rasterizes the new ones at the edge.
4. A change of an item marks the tiles under its old and its new box.
5. During a zoom gesture, the tiles of the level draw scaled, as the meshes of the zoom levels do. At rest, the tiles of the new zoom replace them.
6. Level of detail: a leaf with a box under one device pixel paints one box quad of its fill color, with an alpha from the area of the box.

A layer of the CPU renderer draws the tiles the same way. The quad count of a frame then depends on the window size, and the item count changes only the time of new tiles. The counts that each renderer reaches (GPU on the desktop, CPU, WebGPU, WebGL 2, CPU in the browser) come from the bench of ticket A2 and of ticket E4.

Cost: none for a canvas with `-zoom 1`, `-yorigin top`, and no layer with `-cache on`.

### The tools of an editor

**Pick.** `CANVAS pick X Y ?-halo PX? ?-group? ?-all? ?-hidden? ?-locked?` gives the top leaf at the canvas point, or the top group with `-group`, or each hit in order with `-all`. It follows the true shape, the fill rule, the transform, and the clip, and it skips hidden and locked items by default.

**Snap.** `CANVAS snap X Y ?option value ...?` gives the best snap as a dictionary: `x`, `y`, `item`, `kind`, `distance`, and `guides` (the lines to draw for the feedback, in canvas units).

| Option | Description |
|---|---|
| `-radius PX` | In window pixels at each zoom. Default 8. |
| `-targets LIST` | `point`, `midpoint`, `nearest`, `crossing`, `center`, `corner`, `edgecenter`, `grid`, `guide`, `artboard`, `baseline`. Default: each of them. |
| `-smart LIST` | `edge`, `center`, `gap`, `size`, `angle`. Default: none. Built in ztk#1273 (`src/draw/smartguide.zig`): each axis takes its smallest move, and a target on an item other than `nearest` wins over a smart guide. `edge` and `center` also use the artboards (ztk#1274). |
| `-angles LIST` | The angles of `-smart angle`, in degrees counterclockwise. Default `{0 45 90}`. |
| `-from {X Y}` | The start point of a drag or a segment, for `angle`. |
| `-box {X0 Y0 X1 Y1}` | Snap a moving box: each corner, each edge center, and the center try each target, and the best one wins. The result has `dx` and `dy`. |
| `-tags EXPR`, `-layer NAME` | The filters of the targets. |
| `-exclude TAGORID` | Items that are no target (the moving selection). |
| `-visible BOOL`, `-unlocked BOOL` | Default 1 for both. |
| `-all` | Each candidate in order of distance, as a list of dictionaries. |

The query reads the spatial index in the box of the radius divided by the zoom, so its time depends on the items near the point.

**Guides.** `CANVAS guide create -x X` or `-y Y` (or `-angle A -through {X Y}`), `names`, `delete`, and `configure`. A guide draws in a layer with `-space screen` that the script names with `CANVAS guide layer NAME`. `create` gives the name, `guide1`, `guide2`, and so on, and `cget` gives one option.

Built in ztk#1274 (`src/canvas/guide.zig`, `src/draw/lineguide.zig`). The rank of the targets of `snap`: the points of items and of artboards by distance (corners, edge centers, the center), then the lines (the guides and the edges of the artboards), then the smart guides, the grid, and `nearest`. The nearest line counts first, and its crossing with another line in the radius wins over a point of one line. A vertical or horizontal line leaves the other axis to the nearest line within the radius on that axis, then to the smart guides, then to the grid; no such move goes past the end of an edge. An edge puts its line in `guides` for the feedback of a drag. A guide does not, as it is a line of its own. The result has an empty `item` and the key `name`. The look of a guide: one logical pixel at each zoom, in the text color of the widget at 90/256 of its alpha, under the items of its layer. A canvas has at most 1,000 guides.

**Helpers.** The command `ztk::canvas` (`src/canvas/editor.zig`, Zig as each `ztk::` command) has `select` (the selection, the handles, and the marquee, ztk#1277) and `selection`. Ticket F8 adds `rulers` and `drag CANVAS TAGORID ?-snap OPTIONS? ?-nosnapkey Alt?`. They use only the public subcommands, so the app of the issue can use them or replace them.

**History.** `CANVAS history` records each change of the drawing:

| Subcommand | Description |
|---|---|
| `CANVAS history on ?-limit N?`, `off` | Starts or stops the record. Off by default. |
| `CANVAS history mark ?LABEL?` | Closes the current step. The changes after the last mark are one step. |
| `CANVAS history undo`, `redo` | Applies one step back or forward. |
| `CANVAS history steps` | The labels of the steps, with the current one. |
| `CANVAS history get STEP` | The records of a step as a list: `{create ID TYPE COORDS OPTIONS LAYER PARENT KEY}`, `{delete ...}`, `{coords ID OLD NEW}`, `{config ID OPTION OLD NEW}`, `{order ID OLD NEW}`, `{layer NAME OPTION OLD NEW}`. |

An undo runs the old values through the same code as the commands, so the bindings see the same events.

**Change events.** `CANVAS changes on` makes the canvas send the virtual event `<<CanvasChanged>>` once when the event loop is idle after one or more changes. `CANVAS changes get` gives the changes since the last call as a list of `{ID KIND}` with the kinds `create`, `delete`, `coords`, `config`, `order`, `layer`, and `group`. `CANVAS changes off` stops it and empties the list, and `CANVAS changes` gives 1 or 0. Off by default. The kinds by subcommand (`src/canvas/changes.zig`): `coords` for coords, move, moveto, scale, rotate, the setters of transform, `path reverse`, and the text subcommands on an item with no text; `config` for itemconfigure with a value, addtag, dtag, and the text subcommands on a text item; `order` for raise and lower; `group` for `group add`, `remove`, and `ungroup`, and for a raise or a lower into another group. A change of a paint names no item.

Cost: none while `history` and `changes` are off.

## The API in Tcl

A drawing with two layers, a group with a transform, a path, a gradient, and a snap:

```tcl
canvas .c -width 800 -height 600 -background white
pack .c -fill both -expand 1

.c layer create art
.c layer create marks -space screen
.c layer current art

.c paint create sky -type linear -from {0 0} -to {0 1} -units item \
    -stops {0 #87ceeb 1 #ffffff}

set g [.c create group -tags house]
.c create rectangle 0 40 100 120 -parent $g -fills {{paint sky}} \
    -strokes {{paint #333 width 4 align inside}}
.c create path {M 0 40 L 50 0 L 100 40 Z} -parent $g -fill #b22222
.c transform $g translate 200 200
.c transform $g rotate 10 250 260

.c bbox house          ;# the box of the turned house, in canvas units
.c move house 20 0     ;# changes the translation of the group
.c raise house         ;# the top of the layer art

set p [.c create path {M 100 400 C 200 300 400 500 500 400} -outline #999]
set t [.c create text 0 0 -text "Along the curve" -along $p \
    -alongoffset 50% -alongalign tangent]

set s [.c snap 207 204 -radius 8 -smart {edge center}]
dict get $s kind       ;# corner
```

A boolean operation, the view, and the history:

```tcl
.c history on
set a [.c create oval 0 0 100 100 -fill red]
set b [.c create oval 50 0 150 100 -fill blue]
set u [.c path unite [list $a $b]]
.c history mark "Unite"
.c history undo         ;# the two ovals come back

.c view bind -wheel 1 -pinch 1 -drag 2
.c view box 0 0 1000 1000
.c canvasx 0            ;# the left edge in canvas units at the zoom
```

1,000,000 items:

```tcl
set coords {}
for {set i 0} {$i < 1000000} {incr i} {
    set x [expr {($i % 1000) * 10}]
    set y [expr {($i / 1000) * 10}]
    lappend coords $x $y [expr {$x + 8}] [expr {$y + 8}]
}
.c layer configure art -cache on
lassign [.c bulk create rectangle $coords -stride 4 -fill #4682b4] first last
```

## Export

| Drawing | SVG | PDF (`ztcl::pdf`) | PostScript |
|---|---|---|---|
| Layer | `<g id="NAME" inkscape:groupmode="layer" inkscape:label="NAME">` with `opacity`, `mix-blend-mode`, and `display:none` for a hidden layer | A transparency group XObject when the opacity or the blend is not the default, else the content in place. An optional content group for each layer. | In order, a hidden layer left out |
| Group | `<g transform opacity clip-path mask filter style="mix-blend-mode">` | `q`, `cm`, the children, `Q`. A transparency group with an ExtGState for opacity or blend. | `gsave`, `concat`, `grestore`; an image for opacity or blend |
| Transform | `transform="matrix(a b c d e f)"` | `a b c d e f cm`, with the y axis turned for the page | `[a b c d e f] concat` |
| Rectangle, oval, polygon, line, arc | `rect`, `ellipse`, `polygon`, `polyline`, `path` | Path operators: `re`, `m`, `l`, `c`, `h` | As today |
| Path | `<path d fill-rule>` | `m l c h`, then `f`, `f*`, `S`, `B`, `B*` | `moveto lineto curveto closepath fill eofill stroke` |
| Joins, caps, dashes, miter | `stroke-linejoin`, `stroke-linecap`, `stroke-dasharray`, `stroke-dashoffset`, `stroke-miterlimit` | `j`, `J`, `d`, `M` | `setlinejoin`, `setlinecap`, `setdash`, `setmiterlimit` |
| Stroke align | A clip path of the shape and a stroke of twice the width (SVG 1.1 has no stroke place) | The same: `W n` and a stroke of twice the width | The same |
| Fill and stroke opacity | `fill-opacity`, `stroke-opacity` | ExtGState `ca`, `CA` | An image of the item |
| Several fills and strokes | One element for each, in a `<g>` | One path operator set for each | One for each |
| Linear, radial gradient | `linearGradient`, `radialGradient` with `gradientUnits`, `spreadMethod`, `gradientTransform` | Shading types 2 and 3 with a function of type 3 of the stops | `shfill` of level 3 |
| Conic gradient | No SVG form: an image in a `<pattern>` | A shading of type 6 (Coons patches) for each sector | An image |
| Pattern | `<pattern>` | A tiling pattern | An image under a clip |
| Clip | `clipPath` | `W n` | `clip newpath` |
| Mask | `mask` with `mask-type` | A soft mask in the ExtGState (`SMask`, `Luminosity` or `Alpha`) | An image |
| Blur, shadow | `filter` with `feGaussianBlur`, `feDropShadow` | An image of the CPU renderer | An image |
| Blend | `mix-blend-mode` | ExtGState `BM` | An image |
| Text, spans | `<text>` with a `<tspan>` for each span | `BT`, `Tf`, `Tm`, `Tj` with the embedded font (`ztcl::pdf text`) | As today |
| Text on a path | `<textPath href>` | `Tm` for each glyph | `show` for each glyph |
| Along a path, other items | A `<use>` with a transform for each copy | A form XObject drawn with a `cm` for each copy | One `gsave` for each copy |
| Image, crop | `<image>` with `transform` and a `clipPath` | `Do` with `cm` and `W n` | `image` with a clip |
| Artboard | One file for each artboard with `-artboard`; the `viewBox` is the box | One page for each artboard | `-x -y -width -height` of the box |

The commands:

- `CANVAS svg ?-file F? ?-channel C? ?-artboard NAME? ?-box {X0 Y0 X1 Y1}? ?-tags EXPR?` gives or writes the SVG text.
- `CANVAS svg import DATA ?-parent GROUP? ?-layer NAME?` reads SVG into items: `g` to groups, `transform` to `-transform`, shapes and `path` to path items, the gradients to paints, `text` and `tspan` to text items with spans, `clipPath` and `mask` to `-clip` and `-mask`. It extends the reader of `src/base/svg.zig`. A layer of Inkscape (`inkscape:groupmode="layer"`) becomes a layer.
- `CANVAS pdf` of ztk#1228 maps the new functions with the column above. `ztcl::pdf` has no path, transform, state stack, opacity, blend, shading, or soft mask today. Ticket G1 adds them in ztcl. If ztk#1228 adds a path command first, G1 adds the rest.
- `CANVAS image PHOTO` of Tk 9 gets `-box` and `-zoom`, and a photo writes PNG or JPEG.
- The SVG DOM on the web uses the SVG export for each change from `CANVAS changes`, after ztcl#1272 and ztcl#1278. Ticket G7 writes the design.

## Work with ztk#853

ztk#853 works in `canvas.zig`, `items.zig`, `postscript.zig`, and `tests/canvas/` at the same time. ztk#983 writes `arrowPoly` and `smoothPoints` of `items.zig` again, and ztk#1228 adds `CANVAS pdf`.

1. No ticket of this plan changes the result of a Tk subcommand or of a Tk option. The probes of `tests/canvas/` and their `.out` files stay the same, and each ticket runs `tests/canvas-diff.sh`.
2. No ticket changes `arrowPoly`, `smoothPoints`, the stipples, the text angle, `rotate`, or the parse of the Tk options.
3. Ticket A1 splits `canvas.zig` by its sections first (`docs/dev/architecture.md` lists them), so the tickets of the two issues change different files.
4. Ticket A4 and ticket A5 change the storage of `ItemT`. They start after the open PRs of ztk#853 that change `ItemT` merge, and they keep the functions that `postscript.zig` and the painter call (`itemList`, `optionText`, `itemColors` at `canvas.zig:3050`).
5. The new export functions extend `CANVAS pdf` of ztk#1228 and `postscript.zig`. They add no second writer.

## The plan of tickets

Each ticket is one PR with its tests, its docs of the reference (`docs/reference/`), and its row of `docs/differences.md` when it adds a function that Tk has not. The estimate is in minutes. The order is the order of the work. A ticket can start when the tickets in its "after" column are merged.

### A. The store and the speed

| Ticket | Work | After | Minutes |
|---|---|---|---|
| A1 | Split `canvas.zig` by its sections, with no change of behavior. | | 60 |
| A2 | Bench `canvas-scale`: 10,000, 100,000, and 1,000,000 items (create, pan, zoom by `scale`, change one item, hit test) in `bench/bench.zig`. A test of the bytes of one item. The numbers of today go in this page. | | 90 |
| A3 | Extension options: the rule 3 of this page, with a test that the full list of a Tk item has no new option. | A1 | 60 |
| A4 | The item store in arrays: the core record, the pool of coordinates, the map of ids. A test of the bytes of one rectangle. | A1, A2 | 240 |
| A5 | Interned styles: `Attr` and the option texts shared by equal items. | A4 | 150 |
| A6 | The display order with keys and an ordered tree. | A4 | 150 |
| A7 | The tag index. | A4 | 120 |
| A8 | The spatial index for the paint, `pick`, and `find`. | A4 | 180 |
| A9 | `CANVAS bulk create` and `CANVAS bulk configure`. | A4 | 90 |
| A10 | The bench of A2 in the performance check, with limits. | A8 | 60 |

A6 (ztk#1236) is a list of chunks of up to 512 item pointers (`src/canvas/order.zig`) in place of keys in a tree. An item keeps the 32-bit id of its chunk in the padding of its record, which stays 72 bytes. A neighbor, a delete, and a move of one item touch one chunk and the table of chunk places, and a restack of many items builds the chunks again. With 100,000 items, 20,000 raises by ID take 3 ms (381 before), 20,000 deletes 3 ms (407), and 20,000 `find above` 6 ms (595).

A7 (ztk#1237) keeps, for each tag, an array hash map of the items with the tag (`src/canvas/tagindex.zig`), in place of the numbers of the tags and the sets of slots. `setTags` and the delete of an item change it. A search for one tag, or for an expression with a tag that each match must have under `&&`, reads the set of that tag and sorts it by the display order. A set with more than one item in 8 of the canvas keeps the scan of the display order, which is then faster than the sort.

A8 (ztk#1238) is a loose quadtree (`src/canvas/spatial.zig`). The canvas builds it at the first paint, `pick`, or `find` with 512 items or more. Each change of the box of an item puts the item in a list of changed items, and the next query puts each of them in its place. An image item and a window item stay out of the tree: their box changes with the image or the window, so each query tests them. The box in the tree grows by the half of the largest of `-width`, `-activewidth`, and `-disabledwidth`, so a change of the state needs no change of the tree. A query that gives more than one item in 8 of the canvas falls back to the scan.

B1 (ztk#1241) keeps the transform as the option `-transform` of the shared style of the item (`src/canvas/xform.zig`, `src/canvas/transformcmd.zig`), so an item with no transform pays nothing. The painter draws a shape with a transform through `path.zig` with its points mapped, and a stroke with the width times the scale of the matrix. B2 (ztk#1242) paints text, image, and bitmap items under the transform. Text goes through the turned text of `-angle`, with one matrix for the angle and the transform: a transform that is a turn alone keeps the glyphs that the atlas turns, and any other transform samples each glyph, bilinear. An image or a bitmap samples its pixels under the matrix, bilinear with the color premultiplied, as runs of box quads of one color.

D3 (ztk#1259) keeps the value of `-spans` and the joined text as two option texts of the shared style (`src/canvas/spans.zig`), so an item with no spans pays nothing and has the lists of Tk. The run of a line has the glyphs of all its pieces for the caret, the index, and the selection, and `Run.parts` (`src/text/shape.zig`) has a run for each piece, in its font, for the paint and the outlines. Each span is shaped alone, so no kerning and no bidirectional run crosses a span. Each export writes one text for each span of a line. `CANVAS path fromtext` gives one path in the `-fill` of the item. A new `-text` drops the spans.

C1 and C5 (ztk#1252) came together: the path item, the even-odd and nonzero rules in `path.zig` (the rule `union` of a stroke stays the default), and `CANVAS path data`, `flatten`, `reverse`, `point`, and `outline` (`src/canvas/pathdata.zig`, `src/canvas/pathitem.zig`, `src/canvas/pathcmd.zig`). The PostScript of a path came with G5 (ztk#1282).

C8 (ztk#1255) came before C6: a gradient or a pattern fills each run of coverage of `path.zig` as box quads of at most 16 pixels (linear) or 4 pixels (radial, conic), each with the color of its two ends in `fill` and `fill2`. The box quad has that level gradient in each renderer, so no renderer changed. C6 can replace it with the quad kind `paint`. The `blend` of a layer (B7) and the `align` of a stroke (C9) are stored and draw as `normal` and `center`.

D4 (ztk#1260) places the text (`src/canvas/along.zig`), paints it (`src/canvas/alongpaint.zig`), and exports it (`src/canvas/alongexport.zig`). It has `-along`, `-alongoffset`, `-alongalign`, and `-alongnormal`; D5 has the modes, the spacing, and the profile. The rules follow `textPath` of SVG 2: a glyph is at the point of its middle, a glyph with its middle off the path does not show, and a path of one closed subpath has no end. The horizontal part of `-anchor` is the edge of the text at the offset: `w` is `text-anchor` `start` for text from left to right, and `end` for text from right to left. Three cases are choices of ztk: no text on a path of the length 0, one length for several subpaths, and the lines of a text on the normal. The sources of the rules are in `docs/references/rendering.md`. A text keeps its base line as a list of short spans with their directions, and a point is a binary search. The texts with one value of `-along` are a group with one base line, and the canvas finds a group by its value and by its base item. A change of the box of a base item marks its texts. A new item, new tags, or a new place in the order asks only for the groups of the ID and the tags of the item, and for each group with a tag expression, and marks a group only when its first match changes. A new order of the layers marks each group that names a tag. The visits of texts and groups count against the compute limit. A canvas with no such text pays one test of a count. An animation of colors of the text or of its base item runs in the render thread. An animation that changes the shape or the place of one of them paints both at each tick of the animation clock, because the quads of the text do not go straight from the first paint to the last. The export to SVG writes `direction="rtl"` for a line whose first strong letter runs from right to left, and exchanges `start` and `end` of `text-anchor`. A text with `-spans` keeps the style of each span on the path: a cluster gets the font, the color, and the base line of its piece from `Run.parts`. The paint joins the underline boxes of the clusters of a piece to one shape. SVG gets one `textPath` for each piece, and its underline as a box for each cluster. A glyph turns in the atlas in 1,024 steps. `move` of a text and its base line in one command keeps the offset.

### B. The drawing model

| Ticket | Work | After | Minutes |
|---|---|---|---|
| B1 | `-transform` and `CANVAS transform`; `bbox`, `find`, `pick`, `move`, `scale`, and `rotate` with a transform. | A3 | 150 |
| B2 | The paint of a transformed item: shapes through `path.zig`, text, images, and bitmaps by sampling. | B1 | 180 |
| B3 | The spike of groups: `create group`, `CANVAS group`, `-parent`, the tree, and `find`, `bbox`, `delete`, `raise`, `lower` with a group. Done (ztk#1243), with `pick -group`. | B1 | 180 |
| B4 | Groups with `move`, `scale`, `rotate`, `-state`, and the bindings of the groups above a leaf. | B3 | 120 |
| B5 | Layers: `CANVAS layer`, the default layer, visible, locked, the order across layers. | A6, B3 | 150 |
| B6 | Offscreen RGBA pages in each renderer (CPU, Vulkan, Metal, D3D12, WebGPU, WebGL 2), and the CPU raster of a list of quads into a page. | | 180 |
| B7 | The opacity and the blend mode of groups and layers. | B5, B6 | 150 |

### C. Paths and paint

| Ticket | Work | After | Minutes |
|---|---|---|---|
| C1 | The even-odd rule in `path.zig`; `create path` with the path data of SVG; flatten, paint, `bbox`, and the hit test. | A3 | 180 |
| C2 | `coords`, `move`, `scale`, `rotate`, `index`, `insert`, `dchars`, and `postscript` of a path. | C1 | 90 |
| C3 | Booleans 1: the crossings of segments and the split of segments. | C1 | 180 |
| C4 | Booleans 2: the winding of each piece, the join into contours, and `CANVAS path unite`, `subtract`, `intersect`, `exclude`. | C3 | 180 |
| C5 | `CANVAS path outline`, `flatten`, `reverse`, `data`, `point`. | C1 | 120 |
| C6 | The quad kind `paint` in the CPU, Vulkan, and WebGL 2 renderers: ramps for linear, radial, and conic gradients, and patterns. | B6 | 150 |
| C7 | The quad kind `paint` in the D3D12, Metal, and WebGPU renderers. | C6 | 120 |
| C8 | `CANVAS paint`, `-fills`, `-strokes`, `-opacity`, `-fillopacity`, `-strokeopacity`, `-miterlimit`. | C6, A3 | 180 |
| C9 | `-strokealign` and the `align` of a stroke: inside and outside by the coverage of two shapes. | C8 | 90 |

### D. Effects, text, and images

| Ticket | Work | After | Minutes |
|---|---|---|---|
| D1 | `-clip` and `-mask` on items and groups. | B3, B6 | 180 |
| D2 | `-blur` and `-shadow` on any shape. | B6 | 150 |
| D3 | `-spans` on a text item, with `index`, `insert`, `dchars`, and the selection. | A3 | 150 |
| D4 | Along a path 1: text glyphs on a path. | C5 | 150 |
| D5 | Along a path 2: items and groups in the modes `place` and `repeat`, with the spacing, the normal, and the profile. | D4, B3 | 150 |
| D6 | Along a path 3: the mode `bend`. | D5 | 180 |
| D7 | `CANVAS path fromtext`. | C1 | 120 |
| D8 | `-transform` and `-crop` of an image item. | B2 | 90 |

### E. The view

| Ticket | Work | After | Minutes |
|---|---|---|---|
| E1 | `-zoom`, `-yorigin`, `CANVAS view`, `canvasx` and `canvasy` with a zoom, the scroll region with a zoom. The zoom levels: the scale of a node in each renderer, the paint at the level, text at the zoom. Done: the scale of a node (ztk#1734); `-zoom`, `view zoom|box|center|map|unmap`, the old commands with a zoom, and the zoom levels (ztk#1265). `view bind` too. Left: `-yorigin`. | A8 | 300 |
| E2 | `-space screen` of a layer, `-strokescale`. | E1, B5 | 90 |
| E3 | `CANVAS artboard` with the DIN A sizes, Letter, Legal, and a free size. Done: `create`, `configure`, `cget`, `names`, `delete`, `at`, and the paint under the items (ztk#1267). `svg` and `pdf` take `-artboard NAME`. No `-clip`: an item belongs to no artboard, so the screen does not cut items, and an export of an artboard always cuts at its box. | E1 | 120 |
| E4 | The tile cache of a layer, with the counts of each renderer in this page. | A8, B5, B6 | 240 |
| E5 | The level of detail for leaves under one device pixel. | E4 | 90 |
| E6 | Scaled tiles during a zoom gesture, new tiles at rest. | E4 | 90 |

### F. The tools of an editor

| Ticket | Work | After | Minutes |
|---|---|---|---|
| F1 | `CANVAS pick` with `-group`, `-all`, the lock, the clip, and the true shape. | B4, B5 | 120 |
| F2 | Snap 1: `CANVAS snap` with the targets on items (points, middles, nearest, crossings, centers, corners, edge centers, base lines). | A8, C5 | 180 |
| F3 | Snap 2: the smart guides (edges, centers, gaps, sizes, angles) and the `guides` of the result. | F2 | 180 |
| F4 | Snap 3: `-grid`, `CANVAS guide`, the artboards as targets. Done (ztk#1274). | F2, E3 | 90 |
| F5 | `CANVAS history`. | B5 | 180 |
| F6 | `CANVAS changes` and `<<CanvasChanged>>`. | A4 | 90 |
| F7 | `src/library/canvas.tcl` 1: selection, handles, marquee. | F1 | 150 |
| F8 | `src/library/canvas.tcl` 2: rulers, drag with snap and the key to turn it off, the feedback in a screen layer. | F3, E2 | 150 |

### G. In and out

| Ticket | Work | After | Minutes |
|---|---|---|---|
| G1 | ztcl: `ztcl::pdf` paths, transform, state stack, opacity, blend, shadings, soft mask (an issue of beetlebugorg/ztcl). | | 240 |
| G2 | `CANVAS pdf` of the new functions, on top of ztk#1228. | G1, C8, B7 | 150 |
| G3 | `CANVAS svg`. | C8, D1, D3 | 180 |
| G4 | `CANVAS svg import`, from `src/base/svg.zig`. | G3 | 240 |
| G5 | `postscript` of the new functions. | C8, B7 | 120 |
| G6 | `CANVAS image` with `-box` and `-zoom`. | E1 | 60 |
| G7 | The design of the SVG DOM view on the web (`docs/dev/`), after ztcl#1272 and ztcl#1278. | G3 | 60 |

G5 (ztk#1282): `src/canvas/psitem.zig` puts an item that Tk does not have into a picture of the drawing API, as `CANVAS svg` does, and `src/draw/ps.zig` writes the operators of that picture for both forms of the page. The CPU renderer draws the items that PostScript has no operators for: an opacity, a pattern, a conic gradient, and a text or an image in a picture item. Left: the opacity and the blend mode of a group and of a layer, which need B3 (ztk#1243) and B7 (ztk#1247), the `align` of a stroke (C9), and `-clip` and `-mask` (D1).

### H. Checks and the app

| Ticket | Work | After | Minutes |
|---|---|---|---|
| H1 | A test of tklib code with no change: Plotchart, the diagrams, `canvas::zoom`, the crosshair. | | 120 |
| H2 | App 1: the shell, the file format (the drawing as text), the layers panel with the tree of groups. | B5, F6 | 240 |
| H3 | App 2: the tools select, direct select, pen with handles, pencil with smoothing. | H2, F7, C2 | 240 |
| H4 | App 3: the tools line, rectangle with radius, ellipse, polygon, star, text, eyedropper, hand, zoom. | H3, E1 | 180 |
| H5 | App 4: the properties panel, the gradient handles on the canvas, the effects, the text style. | H4, C8, D2 | 240 |
| H6 | App 5: group, ungroup, enter a group, align, distribute, order, booleans, mask, the tools along a path. | H5, C4, D6 | 180 |
| H7 | App 6: the history panel, copy and paste as SVG, the export menu (SVG, PDF, PNG). | H6, F5, G2, G3, G4 | 150 |
| H8 | App 7: the keys, the context menu, touch and pen input with pressure where the platform gives it. | H7 | 120 |
| H9 | App 8: the page of the playground, the tests of each tool with `ztk::snapshot`, and the run of the file of 1,000,000 items. | H8, E4 | 120 |

### Totals

| Group | Tickets | Minutes |
|---|---|---|
| A. The store and the speed | 10 | 1,200 |
| B. The drawing model | 7 | 1,110 |
| C. Paths and paint | 9 | 1,290 |
| D. Effects, text, and images | 8 | 1,170 |
| E. The view | 6 | 810 |
| F. The tools of an editor | 8 | 1,140 |
| G. In and out | 7 | 1,050 |
| H. Checks and the app | 9 | 1,590 |
| Total | 64 | 9,360 |

The spike of groups that the issue asks for is B3. It can start after A3 with the store of today, and A4 to A6 then move it to the arrays.

## Decisions

The owner approved these on 2026-12-05.

1. A new option of a Tk item type is out of the full list of `itemconfigure ID` until the script sets it (rule 3).
2. The tile cache of a layer is off by default. A script turns it on with `-cache on`.
3. The width of a stroke scales with the zoom by default. `-strokescale 0` keeps it fixed.
4. The new subcommands have plain names (`group`, `layer`, `path`, ...). Each name is checked against the TIPs. When Tk adds a subcommand with one of these names, the name of Tk wins (rule 4).
5. `raise A above B` across groups puts A into the parent of B.
6. The PDF export of the new functions (G2) waits for ticket G1 in ztcl.
