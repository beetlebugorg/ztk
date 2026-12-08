# The drawing API

Status: plan (Q262). The owner asked for a drawing API that the rest of ztk builds on.

## The problem

The renderers of ztk draw only quads: a box, a shadow, a glyph, and an image (`src/render/raster/raster.zig`, `Kind`).
A rectangle or a circle of the canvas is one box quad.
Each other shape goes through the coverage rows of `src/canvas/path.zig` on the CPU.
An image or a bitmap is one box quad for each run of equal pixels in a row.
So a polygon, a line, a path, or an arc costs CPU time at each paint, and the GPU gets many small quads.

The Zig API has no drawing calls.
It has only the canvas items, with option strings: `w.canvasCreateItem(.{ .kind = "oval", .coords = "0 0 9 9", .fill = "red" })`.

## The goal

One drawing API, in Zig, with the same calls in C, Go, and Rust.
The widgets, the canvas, `ztk::scene`, and the apps all draw through it.
The renderers get triangles for each shape, and the shapes stay on the GPU between frames.

## Prior art

The marine chart engines of the same author draw many thousands of shapes at 60 frames a second.
They have the MIT license, so their code can come into ztk with credit in `docs/references/`.

| Project | Part for ztk |
|---|---|
| charttable | `src/layout/earcut.zig`: the triangles of a polygon with holes. `src/layout/line.zig`: the triangles of a stroke, with joins, caps, and the normals for the edge blend. `src/scene/`: batches and the two vertex streams. The triangle pipelines of Metal, Vulkan, and Direct3D 12. |
| lookout-marine | The rules of the retained scene: the anchor and screen offset, the origin of each batch, the damage count, and no timers. |
| tile57 | The pipeline of a style into buckets. |

The rules that ztk takes from them:

- A shape is tessellated one time. A move, a scroll, or a zoom changes a matrix, and the triangles stay.
- Each batch has two vertex streams. Stream A has the geometry. Stream B has the paint: color, width, opacity. A change of the theme or of a color fills stream B again, and does not tessellate.
- The coordinates of a batch are local to its origin, as `f32`. Large coordinates do not lose precision.
- Idle means idle. No frame runs with no damage.
- A frame does not allocate on the render thread.

## The API

The module is `src/draw/`. The Zig name is `ztk.draw`.

```zig
var p = draw.Path.init(gpa);
try p.moveTo(10, 10);
try p.lineTo(90, 10);
try p.arcTo(90, 90, 20);
try p.close();

var pic = draw.Picture.init(gpa);
try pic.fill(p, .{ .color = draw.Color.hex(0x2b6cb0) });
try pic.stroke(p, .{ .color = .black, .width = 2, .join = .round, .cap = .butt });
try pic.rect(gpa, .{ 0, 0, 100, 40 }, .{ .radii = @splat(6), .smooth = true, .color = .{ 1, 1, 1, 1 } });
try pic.text(gpa, 4, 20, "Depth 12 m", .{ .font = "TkDefaultFont", .color = .{ 0, 0, 0, 1 } });
try pic.image(gpa, "chart", .{ 0, 0, 32, 32 }, .{ .nearest = true });
try pic.push(gpa, .{ .transform = draw.Mat.rotate(0.3), .clip = .{ 0, 0, 100, 100 }, .opacity = 0.8 });
try pic.picture(gpa, .{ .ptr = &symbol }, draw.Mat.translate(50, 50));
try pic.pop(gpa);
```

- `Path`: segments in `f32`. `moveTo`, `lineTo`, `quadTo`, `cubicTo`, `arcTo`, `arc`, `rect`, `roundRect`, `ellipse`, `close`. A fill rule of nonzero or even-odd.
- `Paint`: a color, a linear or radial gradient of up to 8 stops, or an image pattern. Opacity.
- `Stroke`: width, join (miter, round, bevel), miter limit, cap (butt, round, square), dashes and their offset.
- `Picture`: a retained list of commands. It keeps the triangles of each shape after the first paint. A picture can draw another picture with a transform, so a symbol is tessellated one time and drawn many times. `rect` is a box quad with radii, smooth corners, a border, and an opacity. `text` is a line of text in a font of Tk, with the left end of its base line at the point; the drawer shapes it at each scale. `image` is a photo by its name, stretched to a rect, with the bilinear or the nearest filter. `push` starts a transform, a clip, and an opacity, and `pop` ends it. `picture` draws another picture, by pointer or by name. A rect, a text, and an image stay quads while the transform keeps the axes. Under a rotation a rect is a mesh with round corners, a text is glyph quads of glyphs turned in the atlas (with the same scale on both axes and no mirror), and an image is left out (a later step). The opacity of a state multiplies the opacity of each command, so overlapping commands blend one at a time, and a turned clip clips to its box on the screen.
- `Color`: sRGB with straight alpha, as `Quad.fill` today.

A box with radii, a shadow, a glyph, and an image stay quads. They are the fast path of the renderers. `Picture.rect` makes a box quad, and `Picture.fill` of a path makes triangles.

The C ABI comes from the Zig API, as for the widgets (`ztk_draw_path_line_to`, `ztk_draw_picture_fill`). Go and Rust wrap the C ABI. Tcl gets `ztk::draw`, a thin command over the same calls.

## The renderers

Each renderer gets one new pipeline: triangles with a position, an edge normal, and a paint index.
The edges get their blend with no multisample buffer:

- A point of a mesh in the scene is an anchor and an offset, in device pixels. The CPU renderer draws at anchor plus offset, with the exact area of each pixel under the triangles.
- A stroke: the GPU moves each offset out by half a pixel, and the fragment shader gives a coverage of `clamp(hw + 0.5 - |offset|, 0, 1)`, with `hw` the half width. The offset of a fan center of a join or a cap is 0, so the same rule rounds them. This is the method of charttable.
- A fill: the triangles inside have a coverage of 1. Each edge that only one triangle has is an outer edge. It gets a band of one pixel, from half a pixel inside (coverage 1) to half a pixel outside (coverage 0).
- `src/render/meshgpu.zig` makes these vertices from the scene for each GPU renderer, so the renderers share one rule.
- The GPU check compares with the CPU: at most 5 % of the pixels more than 2 levels off, and at most 1 pixel of 1000 more than 32 levels off. Only edge pixels differ. On the scenes of the goldens, the fills are at most 32 levels off; the strokes have 17 pixels of 24,000 more than 32 levels off, at the tips of the miters and the ends of a stroke of 1 pixel.
- A miter tip is a little round on a GPU, because its offset is longer than the half width.

The paint index reads a color or a gradient from stream B.

| Renderer | File | Work |
|---|---|---|
| CPU | `src/render/raster/` | A triangle fill with the same edge blend. It is the reference for the goldens. |
| Vulkan | `src/render/vulkan.zig`, `shaders/` | A pipeline from charttable `gpu_vk.zig`. |
| Metal | `src/render/metal.zig` | The shaders of Vulkan in MSL, on the vertices of `meshgpu.zig` (done). |
| Direct3D 12 | `src/render/d3d12.zig`, `mesh.hlsl` | A third pipeline with the vertices of `render/meshgpu.zig` and the shaders of `mesh.hlsl`, a port of `mesh.vert` and `mesh.frag` (step 4). |
| WebGL and WebGPU | `web/ztk.js`, `web/webgpu.js` | The same buffers. |

The order of a scene stays the paint order. Quads and triangles go in one list of draws, and a run of the same kind is one draw call.

## Everything on top

1. The canvas: each item becomes a command of a picture of the canvas. A line, a polygon, an arc, a path, and a smooth curve become triangles, and `path.zig` coverage rows go away. A move of an item changes its transform.
2. The widgets: `paint.zig` writes its boxes, borders, and text through `ztk.draw`. The look stays bit for bit the same, because a box stays a box quad.
3. `ztk::scene` and the retained scene of Q235 (ztk#1598): a node holds a picture. A scroll is a transform of the node.
4. The charts and the games of the examples draw with `ztk.draw`.

## Steps

Each step is one PR from main. Each step has goldens on the CPU renderer, and a check that each GPU renderer gives the same pixels, worst 1.

1. `src/draw/`: `Path`, flatten of curves to a tolerance, earcut fill and the stroke tessellator from charttable. Unit tests: triangle counts, areas, holes, self-crossing paths, joins, caps, dashes.
2. `Picture` and the triangle draw in the scene and the CPU renderer. Goldens of fills, strokes, gradients, and transforms.
3. The triangle pipeline in Vulkan, and the check against the CPU (done: ztk PR of step 3).
4. Metal, Direct3D 12, WebGL, and WebGPU. Metal and Direct3D 12 are done (the ztk PRs of their meshes). Until the others are done they get no mesh quad, and only the goldens make one. On Metal (Apple M-series Mac, 2026-12-08, `ZTK_GPU_STATS=1 zig build test -Dtest-filter=metal`), of 24,000 pixels: draw-fill has 362 more than 2 levels off and none more than 32; draw-stroke 724 and 17; draw-transform 160 and 16. On Direct3D 12 (Intel Iris Xe, Windows 11, 2026-12-08, `ZTK_GPU_STATS=1 zig build test -Dtest-filter=d3d12`), of 24,000 pixels: draw-fill has 365 more than 2 levels off and none more than 32; draw-stroke 728 and 17; draw-transform 160 and 16. The WARP adapter gives 358, 726, and 160, with the same counts over 32. Each scene is within the bound of the GPU check, and `src/tests/d3d12.zig` asserts it on both adapters.
5. The Zig API, the C ABI, Go, Rust, and `ztk::draw`, with their pages in `docs/`. Done: `ztk::draw` (ztk#1673); the calls `draw_create`, `draw_fill`, `draw_stroke`, `draw_clear`, `draw_delete`, and `draw_names` in the Zig API, the C ABI (`ztk/draw.h`), Go, and Rust; and `Ui.picture` in Zig, which gives the `Picture` itself for calls with no path data of SVG.
6. The canvas on pictures. A benchmark: 100,000 line and polygon items, pan and zoom, frame times before and after. Part 1 is done: each solid fill of a canvas item or of a widget shape (`path.mesh`, `paint.fillShape`), and each canvas stroke with no stipple, is a mesh. The shape cache of the canvas keeps no paint with a mesh. Part 2 is done: a gradient or a pattern of `-fills`, and the stipple of a fill or an outline, is one mesh with a paint (`MeshPaint` of `render/raster/raster.zig`, in fields of the quad that a mesh does not read): a ramp row of the image page, as the ramp quad has, or a tile of it that repeats, nearest texel, white where a stipple bit is set and times the color of the item. A mesh vertex has the index of its quad, so the GPU mesh shaders read the paint from the buffer of quads (WebGL 2 sets it in uniforms for each mesh). A move of a node moves the matrix of the paint back (`Scene.resolve`). The span fill stays for a full image page.

   The benchmark is `bench/canvas-pan.tcl`: 100,000 items, half polylines of 20 points and half polygons of 6 with an outline, over a region 40 times a view of 800 by 600; 60 pan steps of `xview` and `yview` and 20 zoom steps of `scale all`, each with its frame. Raspberry Pi 5, 2026-12-08, ReleaseFast, `ztk --headless` (the CPU renderer), medians in ms, before is the base of part 2 (a89540db) and after is part 2:

   | Fill of the polygons | Pan before | Pan after | Zoom before | Zoom after |
   |---|---|---|---|---|
   | Solid | 6.3 | 5.7 | 90 | 96 |
   | Gradient | 12.1 | 9.3 | 96 | 99 |
   | Pattern | 52.4 | 9.2 | 136 | 99 |
   | Stipple | 28.4 | 11.3 | 111 | 99 |

   A pan moves the retained quads and tessellates nothing, so its time is the draw. A zoom by `scale all` changes the coordinates of each item and tessellates each one again: its time is the paint of the whole canvas. A zoom of the view (ticket E1 of `docs/dev/canvas-scene.md`) is a transform of the retained meshes.
7. The widget paint through `ztk.draw`. The goldens do not change. Part 1 is done: the commands `rect`, `text`, `image`, `push`, `pop`, and `picture` of `Picture`, their replay in `scene.Builder.pictureWith`, and the golden draw-commands. On Direct3D 12 (Intel Iris Xe and WARP, 2026-12-08), of 24,000 pixels, 230 differ by more than 2 levels and 2 by more than 32. Part 2 is the recording mode of `scene.Builder`: the paint of a widget fills a picture, and the frame replays it while the widget has no change. Its plan is [widget-recording.md](widget-recording.md). Part 2 is done, on by default (`ZTK_RECORD=0` turns it off).

   The benchmark is `bench/widget-hover.tcl`: `examples/gallery.tcl` in a window of 1000 by 1000, then 200 frames of a hover that comes onto the button Save and leaves it, or 200 frames of a scroll of the text of the gallery by one line. Windows 11 (Intel Core i7-1165G7), 2026-12-08, ReleaseFast, `ztk --headless` (the CPU renderer), the paint stage of `ZTK_FRAME_STATS=1`, the median of three runs, in ms:

   | Frames | Paint each widget (`ZTK_RECORD=0`) | Pictures | p99, pictures |
   |---|---|---|---|
   | Hover over Save | 1.975 | 0.155 | 0.396 |
   | Scroll of the text | 1.939 | 0.172 | 0.422 |
8. The pictures of `ztk::scene` and the nodes of Q235. A node has a scale next to its move (`Node.s`, ztk#1734): a zoom of a picture moves the points of its triangles and makes none. The golden draw-zoom draws one picture at the scales 1, 0.5, and 2 of its node, the last cut by the clip of its node, and each GPU test compares it with the CPU. On Metal (Apple M-series Mac, 2026-12-08, `ZTK_GPU_STATS=1 zig build test -Dtest-filter=metal`), of 24,000 pixels draw-zoom has 642 more than 2 levels off, 4 more than 32, worst 38. The zoom of the view of a canvas follows `docs/dev/canvas-scene.md`.

## Performance targets

- 100,000 polylines of 20 points each: a pan at 60 frames a second on the Vulkan renderer of the Linux host, with no tessellation during the pan.
- A change of the theme on that scene: one fill of stream B, under 5 ms.
- A frame with no damage: no draw.
