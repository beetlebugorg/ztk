# render: from a scene to pixels

This folder draws the frames of ztk. The input is a scene: a flat list of quads (boxes, shadows, glyphs, images, meshes) in paint order, which `src/scene.zig` builds. The output is pixels in a window or in an image. ztk has one renderer for each GPU API and one renderer for the CPU. They use the same formulas, so a window looks the same with each of them.

The widgets do not call this folder. A widget adds quads to a scene, and a renderer reads only the scene.

## How it works

The background of a button goes this way:

1. `App.frame` (`src/app.zig`) paints the widget tree. The paint function of the button calls `paint.box`, and `Builder.box` in `src/scene.zig` appends one `Quad` of the kind `box`.
2. The app puts the scene and the changed parts of the glyph atlas in a `Frame` and calls `RenderThread.submit` (`thread.zig`).
3. The `Target` of the backend (`Target.draw` in `thread.zig`) draws the frame on the render thread.
4. A GPU renderer (`vulkan.zig`, `metal.zig`, or `d3d12.zig`) calls `Batch.build` (`batch.zig`), which leaves out the hidden quads and gives simple boxes to cheap pipelines. The shader then computes the color of each pixel from the quad.
5. Without a GPU, `Back.draw` in `cpuframe.zig` compares the quads with the last frame and draws only the damage, the rectangles that changed, through `cpu.zig` and the module [raster](raster/README.md).

The render thread keeps the last frame while it has an animation or a drag, and draws it again for a new time or pointer position. So an animation and a drag move while a script is busy. A backend that does not set `Platform.thread_safe_draw`, such as Wayland or X11, draws on the UI thread through the same code (`inline_draw`).

## Where to look

| To change | Open |
|---|---|
| The look of a quad: a corner, a border, a shadow, a gradient | `raster/raster.zig` for the formula, then each shader |
| The fields of a quad | `Quad` in `raster/raster.zig`, then each shader and the web renderers |
| The way that a widget makes quads | `src/scene.zig` and `src/paint.zig` |
| The Vulkan shaders | `shaders/*.vert` and `shaders/*.frag` |
| The Direct3D shaders | `shaders/*.hlsl` |
| The Metal shaders | The source text in `metal.zig` |
| The browser renderers | `web/ztk.js` (WebGL 2) and `web/webgpu.js` (WebGPU) |
| The edges of paths on a GPU | `meshgpu.zig` |
| The parts of a frame that draw again | `sceneDamage` and `History` in `renderer.zig`, and `cpuframe.zig` |
| The GPU of a Raspberry Pi with no operating system | `gpu/device.zig` and `gpu/v3d.zig` |

## What to watch out for

- The math is in several places: the raster module, GLSL, HLSL, Metal, and the two web renderers. A change of a formula or of the layout of `Quad` goes in all of them. The tests of each GPU renderer compare its pixels with the CPU renderer.
- The render thread reads only its frame. It must not touch a widget, a style, or an interpreter value.
- `submit` replaces a frame that waits and did not start. The atlas patches of the old frame then move to the front of the new one. Keep that move: without a patch, the atlas of the target does not have the glyphs of the frame.
- A target has its own copy of the atlas. It must apply the patches of a frame before it draws.
- The GPU libraries open at run time. When Vulkan does not open, `init` gives `error.NoVulkan`, and the backend uses the CPU renderer (Direct3D 12 falls back the same way). The files that end in `_off.zig` are stand-ins for a build with the renderer left out.
- This folder imports `base`, `sys`, `text`, and the scene. It imports no widget and no backend ([the layer rules](../../docs/dev/architecture.md)).

## How to test it

```sh
zig build test -Dtest-filter=scene
zig build test -Dtest-filter=cpu
zig build test -Dtest-filter=vulkan
```

Use the filter `metal` on macOS and `d3d12` on Windows. The tests are in `src/tests/scene.zig`, `renderthread.zig`, `vulkan.zig`, `metal.zig`, and `d3d12.zig` of the same folder, and in the files here. The reference pictures are in `tests/golden/`. A failed picture test writes `NAME.actual.png` and `NAME.diff.png` beside the reference. Do not change a reference to make a test pass.

`tests/web.sh` checks the browser renderers. `tools/speed-guard.tcl check` finds a slow draw and needs a ReleaseFast build. To force a renderer in a window, set `ZTK_RENDERER` to `cpu`, or to `vulkan` on Linux and `d3d12` on Windows (`backend.zig` has the list).

## More

- [The integer raster](../../docs/dev/raster-spec.md)
- [The drawing API and its meshes](../../docs/dev/drawing-api.md)
- [The GPU with no display server](../../docs/dev/direct-gpu.md)
- [The performance review](../../docs/dev/perf-review.md)
- [The sources of the rendering code](../../docs/references/rendering.md)
