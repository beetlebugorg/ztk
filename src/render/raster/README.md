# raster: the pixel loops of the CPU renderer

This module turns quads into bytes of an image. It has the coverage math (how much of a pixel a round corner, a border, or a shadow covers) and the loops that blend each pixel. It is a Zig module of its own, `raster`, so that the build can compile it at full speed while the rest of ztk is a Debug build or a small web build.

`render/cpu.zig` is its caller. The [README of render](../README.md) has the path from a widget to this point.

## How it works

A gray round box goes this way:

1. `cpu.zig` calls `renderRegionBoxes` in `raster.zig` with the quads and the rectangle to draw. When the core of an opaque box of one color covers at least half of the rectangle, that part gets no clear and none of the quads under the box (`occluder`).
2. The region is cut into tiles. For each tile, `lower` in `lower.zig` turns the quad into a few primitives. This step has the float math of the quad and makes the masks of its edges.
3. `runAll` in `prim.zig` runs the primitives with integer math only.
4. A quad of a kind with no lowering, or whose lowering does not fit the scratch memory of a tile, draws with the float code (`drawFloat`).

The code of the primitives has one source: the shaders `shaders/prim_*.tcl`, after the procs of `shaders/prim.tcl`. At build time, `tools/prim-gen` compiles them to the Zig module `prim_lanes`. The driver of the Raspberry Pi GPU compiles the same files for its own processor, so the CPU and that GPU give the same bytes.

## Where to look

| To change | Open |
|---|---|
| The shape of a corner, a border, or a shadow | `shapedDistance`, `boxCoverage`, and `shadowCoverage` in `raster.zig` |
| The primitives that a kind of quad becomes | `lower` in `lower.zig` |
| The rule of a primitive | Its shader in `shaders/`, and `refRun` in `prim.zig`, the reference for the tests |
| The C functions of the separate library | `export.zig` |

## What to watch out for

- The module imports `std` and the generated `prim_lanes` only. An import of another part of ztk breaks the separate build. `docs/dev/architecture.md` still gives `std` as the only import.
- A Debug build of ztk links this code as a ReleaseFast library through `export.zig`. The library has a C ABI, so `Quad` and `Ext` are `extern` structs.
- The GPU shaders in `render/shaders/`, `render/metal.zig`, and `web/` follow the coverage math of this folder. Change them together.
- A pixel must get the same value in a full draw and in a draw of one region. The damage of a frame depends on it.
- `prim_lanes.zig` is a generated file. Edit the shader.

## How to test it

The tests are in the files here, and `zig build test` runs them as a separate test program:

```sh
zig build test -Dtest-filter=raster
zig build test -Dtest-filter=primitives
zig build test -Dtest-filter=lowered
```

`src/tests/prim_qpu.zig` runs the same primitives in an emulator of the Pi GPU and compares each pixel.

## More

- [The integer raster spec](../../../docs/dev/raster-spec.md)
