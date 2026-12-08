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
try pic.rect(.{ 0, 0, 100, 40 }, .{ .radius = 6, .smooth = true, .color = .white });
try pic.text(font, "Depth 12 m", .{ 4, 20 }, .{ .color = .black });
try pic.image(img, .{ 0, 0, 32, 32 });
try pic.push(.{ .transform = draw.Mat.rotate(0.3), .clip = .{ 0, 0, 100, 100 }, .opacity = 0.8 });
pic.pop();
```

- `Path`: segments in `f32`. `moveTo`, `lineTo`, `quadTo`, `cubicTo`, `arcTo`, `arc`, `rect`, `roundRect`, `ellipse`, `close`. A fill rule of nonzero or even-odd.
- `Paint`: a color, a linear or radial gradient of up to 8 stops, or an image pattern. Opacity.
- `Stroke`: width, join (miter, round, bevel), miter limit, cap (butt, round, square), dashes and their offset.
- `Picture`: a retained list of commands. It keeps the triangles of each shape after the first paint. A picture can draw another picture with a transform, so a symbol is tessellated one time and drawn many times.
- `Color`: sRGB with straight alpha, as `Quad.fill` today.

A box with radii, a shadow, a glyph, and an image stay quads. They are the fast path of the renderers. `Picture.rect` makes a box quad, and `Picture.fill` of a path makes triangles.

The C ABI comes from the Zig API, as for the widgets (`ztk_draw_path_line_to`, `ztk_draw_picture_fill`). Go and Rust wrap the C ABI. Tcl gets `ztk::draw`, a thin command over the same calls.

## The renderers

Each renderer gets one new pipeline: triangles with a position, an edge normal, and a paint index.
The edge normal gives a blend of one pixel at the edge of a shape, as in charttable, so no multisample buffer is necessary.
The paint index reads a color or a gradient from stream B.

| Renderer | File | Work |
|---|---|---|
| CPU | `src/render/raster/` | A triangle fill with the same edge blend. It is the reference for the goldens. |
| Vulkan | `src/render/vulkan.zig`, `shaders/` | A pipeline from charttable `gpu_vk.zig`. |
| Metal | `src/render/metal.zig` | A pipeline from charttable `gpu_metal.zig`. |
| Direct3D 12 | `src/render/d3d12.zig`, `quad.hlsl` | A pipeline from charttable `gpu_d3d12.zig`. |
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
3. The triangle pipeline in Vulkan and WebGL. The check of the same pixels.
4. Metal, Direct3D 12, and WebGPU.
5. The Zig API, the C ABI, Go, Rust, and `ztk::draw`, with their pages in `docs/`.
6. The canvas on pictures. A benchmark: 100,000 line and polygon items, pan and zoom, frame times before and after.
7. The widget paint through `ztk.draw`. The goldens do not change.
8. The pictures of `ztk::scene` and the nodes of Q235.

## Performance targets

- 100,000 polylines of 20 points each: a pan at 60 frames a second on the Vulkan renderer of the Linux host, with no tessellation during the pan.
- A change of the theme on that scene: one fill of stream B, under 5 ms.
- A frame with no damage: no draw.
