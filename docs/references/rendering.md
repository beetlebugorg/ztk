# Rendering

The renderers of ztk have their own code. This page lists the methods.

## The distance to a rounded box

Inigo Quilez, "2D distance functions". https://iquilezles.org/articles/distfunctions2d

**License:** Article

**How ztk uses it:** the CPU renderer and each shader compute the signed distance from a pixel center to a box with four corner radii. The coverage of a pixel is that distance, limited to one pixel. ztk has its own code for the function.

## One quad form for a user interface

The idea to draw a complete user interface as one list of instanced quads, with the rounded corners, the borders, and the shadows computed in the fragment program, is common in GPU user interface toolkits. ztk does not follow the code of one of them.

## Color blend

The "source over" operator of Thomas Porter and Tom Duff, "Compositing Digital Images", SIGGRAPH 1984.

**License:** Paper

**How ztk uses it:** each quad blends over the target with straight alpha, on the sRGB values, as CSS does.

## The font file format

The OpenType specification, Microsoft. https://learn.microsoft.com/en-us/typography/opentype/spec/

The `name` table (the family names 1 and 16), the `OS/2` table (`usWeightClass` and the bits of `fsSelection`), and the font collection header (`ttcf`) of the OpenType specification. `src/text/fontdir.zig` reads them for the index of the installed fonts of Linux.

The TrueType Reference Manual, Apple. https://developer.apple.com/fonts/TrueType-Reference-Manual/

**License:** Specifications

**How ztk uses it:** `src/text/ttf.zig` reads the tables `head`, `hhea`, `maxp`, `hmtx`, `name`, `cmap`, `loca`, `glyf`, and `GPOS` as these documents define them. ztk has its own parser and has no code of FreeType, HarfBuzz, or another font library.

## The CFF outlines

Adobe Technical Note 5176, "The Compact Font Format Specification", and Adobe Technical Note 5177, "The Type 2 Charstring Format". The `CFF ` table of the OpenType specification refers to them. https://adobe-type-tools.github.io/font-tech-notes/

**License:** Specifications

**How ztk uses it:** `src/text/cff.zig` reads the INDEX and DICT structures, the Font DICTs of a CID-keyed font, and the charstrings as these documents define them. It has quadratic curves in place of the cubic curves. ztk has no code of another font library. The program fontTools (MIT) made the two test fonts and the values that `src/tests/cff.zig` compares with. ztk does not use it.

## The glyph rasterizer

Sean Barrett, "How the stb_truetype Anti-Aliased Software Rasterizer v2 Works". https://nothings.org/gamedev/rasterize/

Raph Levien, "Inside the fastest font renderer in the world" (2016). The planner did not check a link for this article.

**License:** Articles

**How ztk uses it:** `src/text/raster.zig` uses the method of signed areas: each edge adds its signed coverage to an accumulation buffer, and a sum along each row gives the coverage of each pixel. ztk has its own code and has no code of `stb_truetype` or `font-rs`.

A task that adds a method to a renderer adds its source here.

## The signed area rasterizer

The method of an accumulation buffer for the signed area under each line segment, summed along each row, is described in the public write-ups of font rasterizers (for example the "font-rs" article by Raph Levien and the sparse-coverage method of "stb_truetype" version 2). ztk has its own code. It does not copy a function from either source.

**How ztk uses it:** `src/text/raster.zig` flattens each quadratic curve, adds each segment to the buffer, and sums each row to get an 8-bit coverage image.

## The area of a quadratic curve

The area between a parabola and its chord is 2/3 of the area of the triangle that the two end points and the control point make. The tests use this fact to check the rasterizer with an independent area.

## Pair adjustment kerning

The GPOS table of the OpenType specification, lookup type 2 (pair adjustment) in formats 1 and 2, and lookup type 9 (extension). `src/text/ttf.zig` reads the `kern` feature of the `DFLT` and `latn` scripts.

## The underline and the strikeout

The OpenType specification: `underlinePosition` and `underlineThickness` of the `post` table, `yStrikeoutPosition` and `yStrikeoutSize` of the `OS/2` table, and the tags `undo`, `unds`, `stro`, and `strs` of `MVAR`.

**License:** Specification

**How ztk uses it:** `src/text/ttf.zig` reads the values, and `Fonts.metrics` of `src/text/font.zig` gives the two lines in whole logical pixels. These rules are of ztk: each line is one pixel thick or more, and at most a sixth of the line height. Both lines stay in the line box, but the underline starts one pixel or more under the baseline. In a face or a `line-height` with too few rows below the baseline, such as Press Start 2P, the underline passes the bottom of the line box.

## The distance function of a rounded box

The signed distance of a point to a rounded rectangle is a public formula. Inigo Quilez describes it on the page "Distance Functions" (https://iquilezles.org/articles/distfunctions2d/). The formula is: `q = abs(p - center) - half_size + r`, and the distance is `min(max(q.x, q.y), 0) + length(max(q, 0)) - r`. `src/render/renderer.zig` has this formula in `roundedDistance`, with one radius for each corner. `src/render/shaders/quad.frag` has the same formula in the same order. The coverage of a pixel is `clamp(0.5 - distance, 0, 1)`, which is a filter of one pixel. The shadow uses a smooth step of the distance over the blur width.

**License:** The article is not code. ztk has its own code.

## The Vulkan renderer

The Vulkan specification, version 1.0 core: the render pass, the graphics pipeline with instance rate vertex input, the push constants, the image barriers, and the buffer to image copies. https://registry.khronos.org/vulkan/

**License:** Specification

**How ztk uses it:** `src/render/vulkan.zig` uses only Vulkan 1.0 core functions and the extension `VK_EXT_debug_utils` when validation is on. The blend is `ONE` and `ONE_MINUS_SRC_ALPHA` with a premultiplied output color, so that a box with a fill and a border blends in one step. The result equals "source over" of the CPU renderer. The CPU renderer blends the fill and the border in two steps. The two differ by at most 2 levels in a channel in the tests.

## The Direct3D 12 renderer

The Direct3D 12 and DXGI documentation of Microsoft, and the headers `d3d12.h`, `dxgi1_6.h`, and `d3dcompiler.h` of the Windows SDK 10.0.26100.0: the root signature with root shader resource views, the committed resources in upload and readback heaps, the resource barriers, the placed footprint copy, the fence, and `D3DCompile`. https://learn.microsoft.com/windows/win32/direct3d12/

**License:** Documentation, and the license of the Windows SDK. This page did not check the text of that license.

**How ztk uses it:** `src/render/d3d12_api.zig` has its own Zig declarations of the methods, the interface IDs, the structures, and the constants that the renderer calls. The slot of each method is its place in the C table of the header. `src/render/d3d12.zig` draws the quads with one instanced draw, the quads in a structured buffer, and the formulas of `src/render/renderer.zig` in HLSL. The blend is that of the Vulkan renderer.

## WebGPU and WGSL

W3C, "WebGPU" and "WebGPU Shading Language" (Candidate Recommendations). https://www.w3.org/TR/webgpu/ and https://www.w3.org/TR/WGSL/

**License:** Specifications

**How ztk uses it:** `web/webgpu.js` draws the quads of a scene with one instanced draw, the quads in a storage buffer, and the formulas of `src/render/renderer.zig` in WGSL.

## sRGB to Display P3

The matrix from linear sRGB to linear Display P3 comes from the primaries and the D65 white point of the two color spaces, as CSS Color Module Level 4 gives them. https://www.w3.org/TR/css-color-4/

**License:** Specification

**How ztk uses it:** the WebGPU renderer converts each color of the scene to P3 on a `display-p3` canvas.

## The triangles of a fill and of a stroke

`src/draw/earcut.zig` makes the triangles of a polygon with holes. It comes from `src/layout/earcut.zig` of [charttable](https://github.com/beetlebugorg/charttable) (MIT, the same author), a port of [earcut](https://github.com/mapbox/earcut) by Mapbox (ISC license): rings as linked lists, the hole bridges of David Eberly ("Triangulation by Ear Clipping", Geometric Tools, 2002), a z-order hash for the ear test, and three stages that repair a ring that crosses itself.

`src/draw/stroke.zig` makes the triangles of a stroke. It comes from `src/layout/line.zig` of charttable, with the joins, the caps, and the dash cuts of [lookout-marine](https://github.com/beetlebugorg/lookout-marine) (MIT, the same author). A vertex has an anchor on the line and an offset in pixels, so a transform of the anchors keeps the width of the line.

## Text on a path

W3C, "Scalable Vector Graphics (SVG) 2", the element `textPath` of the chapter Text. https://www.w3.org/TR/SVG2/text.html

**License:** W3C Document License for the text. ztk uses the rules and has no copy of the text.

**How ztk uses it:** `src/canvas/along.zig` places the clusters of glyphs of a canvas text with these rules. The rules come from two kinds of notes on the page.

From quotes of sections 11.8.2 and 11.8.3:

- "Position the glyph such that the glyph-midline passes through the midpoint-on-the-path", with the axis of the glyph parallel to the tangent there.
- "Glyphs whose midpoint-on-the-path are off the path are not rendered."
- On one closed subpath, text shows "along one complete circuit of the path": from the start "until the initial position along the path is reached again", or "from the middle point in both directions".
- A percentage of `startOffset` is of the entire path. "Negative values and values larger than the path length (e.g. 150%) are allowed".

From a summary of section 11.5, "Position on path", and not from its words: the test of the middle on an open path, the limits on a closed path for each `text-anchor` and `direction`, the wrap by the length of the path, and the place of the later parts of a cluster.

The notes have no rule for a path of the length 0 and for several subpaths. ztk shows no text on the first, and joins the lengths of the second with no wrap. ztk has no `side`: `CANVAS path reverse` turns the path.

## The crossings of the segments of a path

John D. Hobby, "Practical segment intersection with finite precision output", Computational Geometry 13 (1999), and Leonidas J. Guibas and David H. Marimont, "Rounding arrangements dynamically" (1998), describe snap rounding: each crossing goes to a point of a grid, and a segment that passes a point closely goes through that point.

**License:** Papers

**How ztk uses it:** `src/draw/crossings.zig` splits the chords of the paths on a grid of whole numbers with this idea, and repeats the pass until no chord crosses another. The implementer knew the idea and did not read the two papers for this work. ztk has its own code and has no code of a clipping library.
