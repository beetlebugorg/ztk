# The integer raster spec

The raster of ztk draws each pixel with one definition in integer math. The CPU (`src/render/raster/`) and the GPU (the QPU shaders of `src/render/raster/shaders/`) follow it, so the two give the same bytes by construction. The owner chose this on 2026-12-17, after a board test showed that the float math of the QPU truncates: 0.12 % of the blends of the float raster came out 1 level off on the GPU.

## Two layers

1. **Lowering.** Each quad of a scene becomes a list of **primitives**: boxes of pixels with a fixed rule for each pixel. Only the lowering uses float math: the geometry of round corners, the profile of a blur, the stops of a gradient. Its results are data: rectangles, color bytes, weights, and small textures (masks and color tables). The lowering runs on the CPU, and the CPU and the GPU both read its data.
2. **Execution.** Each primitive runs with integer math only, from one source: its shader in the shader language of ztcl (`src/render/raster/shaders/prim_*.tcl`, after the procs of `prim.tcl`). The V3D driver of ztcl takes these shaders as its programs at start (`loadPrograms`), and each primitive becomes one item of a tile job. The shader compiler of ztcl writes it two times: as QPU code, and as Zig of 16 lanes (`tools/prim-gen` writes `prim_lanes.zig` at build time). The Zig uses the functions of `src/qpu/lanes.zig` of ztcl, which give the bits of the QPU for each op. So the CPU and the GPU run the same ops in the same order.

The tests:

- `refRun` in `prim.zig` is the reference of the spec: the rule of each primitive, a pixel at a time, written by hand. The code from the shaders must give its bytes on random primitives, on targets with and with no alpha.
- The QPU code in the emulator of ztcl (`src/qpu/sim.zig`) must give the same bytes too, with no board.

## The arithmetic

All values are bytes (0 to 255) or integers below 2²⁴, so that each product fits the 24-bit multiply of the QPU.

- `div255(x)`, for `0 ≤ x ≤ 255·255`: `t = x + 128; (t + (t >> 8)) >> 8`. It equals `x / 255` rounded to the nearest, with no division.
- `mul8(a, b) = div255(a · b)`: the product of two weights.
- **The blend** of a color byte `c` with weight `w` over a byte `d`: `div255(c·w + d·(255 − w))`. For a target with alpha, the alpha byte is `div255(255·w + d·(255 − w))`; for an opaque target it stays.
- A weight of 0 leaves the pixel; a weight of 255 writes `c`.

## The primitives

Each primitive has a rectangle of whole pixels `x0, y0, x1, y1`, cut to the clip and to the target. A clip edge inside a pixel gives its own primitive with the coverage of that column or row as a weight (`alpha` below). The primitives run in the order of the list.

| Primitive | Data | Weight of the pixel `(x, y)` | Color |
|---|---|---|---|
| `fill` | color `c`, weight `a` | `a` | `c` |
| `mask` | A8 texture `m` (base, `sx`, `sy`), color `c`, weight `a` | `mul8(m[base + x·sx + y·sy], a)` | `c` |
| `lcd` | three A8 coverages for each pixel, color `c`, weight `a` | each channel: `mul8(m_i, a)` | `c` |
| `tex` | RGBA texture, an affine texel address, weight `a` | `mul8(texel.a, a)` | `texel.rgb` |
| `texmask` | `tex` and `mask` | `mul8(mul8(texel.a, m), a)` | `texel.rgb` |
| `bilin` | RGBA texture, an affine position, `edge` | `mul8(sample.a, a)` | `sample.rgb` |

- **The texel address** of `tex` is integer and affine: `u = (ux·x + uy·y + u0) >> 16`, `v = (vx·x + vy·y + v0) >> 16`, each clamped to the texture. An image at 1:1 has `ux = vy = 1 << 16`. A scaled image takes the nearest texel. A linear gradient is a texture of one row: the CPU writes the color of each position along the line, and `u` follows the line.
- **The sample of `bilin`** is the mean of the four texels around the position, with 8-bit fractions: the position is clamped to the last texel a read starts at (2 texels before the end for an image of the atlas page, with its border texel; 1 for a texture with `edge` 1), then `x0 = u >> 16`, `fx = (u >> 8) & 255`, `x1 = min(x0 + 1, w − 1)`, and each channel is `((c00·(256 − fx) + c10·fx)·(256 − fy) + (c01·(256 − fx) + c11·fx)·fy + 32768) >> 16`.
- **A mask with `sx = 0` or `sy = 0`** repeats one column or one row: the edges of a blurred shadow and the edge strips of a box are 1D profiles.

## The lowering of each kind

| Kind | Primitives |
|---|---|
| Box of one color, square corners | `fill` for the inside; a `fill` with the edge coverage for each edge column and row with a part of a pixel |
| Round box, smooth or stepped corners | the inside and the edge strips as above; a `mask` for each corner, from the distance math of today, cached by radius, shape, and the fraction of the position |
| Border | the same pieces for the ring between the outer and the inner shape, with the border color; the fill inside |
| Gradient fill (`fill2`, a window) | `tex` with a color table; `texmask` on round corners |
| `ramp` (stops) | `tex` with the table of `rampColor` |
| Shadow | `fill` for the full inside; `mask` profiles (1D) for the edges and masks for the corners, from `shadowCoverage` |
| Glyph | `mask` on the atlas page, `a` = fill alpha × opacity |
| Subpixel glyph | `lcd` on the atlas page |
| Image, external image | `bilin`; `tex` for the nearest filter (`params[0]`) |
| Mesh | a `mask` of its coverage over the box of the pixels it covers, and nothing where it covers none, from the cells of `drawMeshRows`; `texmask` for a mesh with a texture |
| Hole | `fill` with the hole rule of `drawHole` |
| A quad with a node (a transform) | the flattened scene of today, then as above |

A mask of the lowering is data of the frame: the CPU computes it once and keeps it in a cache with a key of its inputs.

## The order of work

1. The arithmetic and the six primitives, with tests of `div255` over all inputs. Done.
2. The six shaders in the language of ztcl, run on the CPU from the same source and compared with the reference and the emulator. Done.
3. The lowering, kind by kind, from the most common in the film: boxes, glyphs, images, round boxes, borders, gradients, shadows, meshes. For each kind, the random scenes of the raster comparison check that the new bytes are within 2 levels of the float raster.
4. The split of a frame on the Pi: each tile of 64 by 64 pixels goes to the GPU or to a core.
