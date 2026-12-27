# Variable fonts

This is the spec of #892. The built-in Inter has two static faces, so `font-weight: 500` draws as 400 and `600` draws as 700. The owner decided on 2026-12-03 to ship the variable font of Inter in place of more static files. This page names each table that ztk must read, each decision, and the parts of the work.

## The file

`InterVariable.ttf` of the release archive 4.1 of Inter, at the root of the archive, with no change. Its SHA-256 is `4989b125924991b90d05b2d16e0e388c48f7d5bb8b30539bbf9c755278d0ccaf`. It has TrueType outlines (`glyf`), so the rasterizer stays as it is.

The sizes, measured on 2026-12-04 on a Linux machine with an Intel Xeon at 2.10 GHz, with `stat` and `gzip -9`:

| File | Bytes | gzip -9 |
|---|---|---|
| `Inter-Regular.ttf` | 411,640 | 198,292 |
| `Inter-Bold.ttf` | 420,428 | 203,055 |
| The two static faces | 832,068 | 401,347 |
| `InterVariable.ttf` | 879,708 | 462,211 |

The variable file costs 47,640 bytes more than the two static faces, and 60,864 more after gzip.

The tables of the file, read with a script of the table directory and the headers (the bytes of each table):

| Table | Bytes | What ztk reads in it |
|---|---|---|
| `fvar` | 182 | Two axes: `opsz` from 14 to 32, default 14, and `wght` from 100 to 900, default 400. Nine named instances. |
| `avar` | 52 | A map for each axis: 3 pairs for `opsz` (the identity), and 7 pairs for `wght`. The map of `wght` is not the identity: 0.2 goes to 0.18, 0.4 to 0.36, 0.6 to 0.54, and 0.8 to 0.76. |
| `gvar` | 456,620 | The deltas of the points of 2,937 glyphs, with 2 axes, 5 shared tuples, and long offsets. |
| `HVAR` | 11,239 | The deltas of the advances: an item variation store with 5 regions and 10 data sets, and an advance map. It has no map of the left side bearings. |
| `MVAR` | 168 | The deltas of `stro`, `strs`, `undo`, `unds`, and `xhgt`. The ascent, the descent, and the line gap do not change with the weight. |
| `GDEF` | 8,322 | Version 1.3, with an item variation store of 5 regions. |
| `GPOS` | 153,994 | The kerning and the marks. A value record can point to the store of `GDEF` (a device table of the format 0x8000), so the kerning changes with the weight. |
| `STAT` | 220 | Not read. |

At the default (`wght` 400, `opsz` 14), the advance of each of the 2,852 code points of `cmap` equals the advance in `Inter-Regular.ttf` (a script of `cmap` format 12 and `hmtx`, 2026-12-04). Both files have 2,937 glyphs.

## Decisions

These are closed. A change needs the owner.

1. **The faces.** `InterVariable.ttf` replaces `Inter-Regular.ttf` and `Inter-Bold.ttf` in `assets/fonts/`, in the native program and in `ztk.wasm`. The built-in slots are 0, Inter, and 1, JetBrains Mono, in the program and in the list of files of the web build. The static faces stay in `assets/fonts/` for the tests, which compare the two. The italic file is not part of this work: an italic text stays upright, as today.
2. **The weight.** `FontDesc.weight` (100 to 900) is the value of `wght`, clamped to the axis. There is no step: 450 gives 450. Tk's `bold` stays 700 and `normal` stays 400.
3. **The optical size.** `opsz` stays at its default, 14, for each size. So the weights 400 and 700 draw as the static faces of today. A later issue can follow `font-optical-sizing: auto` of CSS.
4. **A font of the app.** `font create` and `ztk::font add` with a variable file give the same reading. A face of the app with `fvar` is no longer `error.Unsupported`. A face with `CFF2` stays unsupported.
5. **The fonts of the system.** No change. The finder of Linux and DirectWrite give their own faces. A variable file that the finder returns is read as in decision 4.
6. **The cache.** A `Font` is one face, one size, one scale, and one point on the axes. The key of `Fonts.cache` gets the normalized coordinates, as two `i16` of F2DOT14. The atlas keys its images by `*Font` today, so each weight gets its own images with no change to `atlas.zig`.
7. **Where the deltas apply.** The outline is made at the point on the axes when the atlas rasterizes a glyph, the one place that reads an outline today (`atlas.zig`). The atlas keeps the coverage, so a glyph is instanced one time for each font, glyph, and subpixel offset. No second cache of outlines is needed.
8. **The advances.** `Font.advance` applies `HVAR`. The fonts of one variable face at one point on its axes share one table of advances (`Fonts.advancesAt`), so each size and scale of a weight uses the same table. A glyph gets its advance at its first use (2,937 entries of `i32`, 11,748 bytes for one weight). The layout of text calls `advance` for each glyph, so the cost after the first call is one load.
9. **The kerning.** `Face.kerning` adds the delta of the device table of the value record. `Font.kern_cache` already keeps the result for each font. A miss reads the flat tables of `ttf.KernIndex` (ztk#1055), so it needs no search of the coverage and class tables.
10. **The metrics.** The ascent, the descent, and the line gap come from `hhea` and do not vary in Inter. ztk reads `MVAR` for `xhgt`, `unds`, `undo`, `strs`, and `stro`, and for `hasc`, `hdsc`, and `hlgp` when a font of the app has them. The left side bearing comes from the instanced outline: `xMin` of its points, as the OpenType spec says when `HVAR` has no map of the bearings.
11. **Overlaps.** The outlines of a variable font can overlap, where the static faces had their overlaps removed. The coverage of the rasterizer is the absolute value of the signed area, limited to 1. Two contours with the same direction give a sum of 2 inside. The limit makes it 1, so an overlap is filled. Where two edges cross in one pixel, the coverage can be a little high. The picture test checks this at 13 logical pixels and scale 1 and 2.
12. **Limits.** At most 4 axes, 64 regions, and 4,096 tuple variations for one glyph. A larger font gives `error.Unsupported`. Each read checks its offset, as in the rest of `ttf.zig`.

## The math

All from the OpenType specification, chapter "OpenType Font Variations Overview", and the chapters of each table. No code of another font library is copied.

- **Normalize.** A user value `v` on an axis with `min`, `default`, and `max` gives `(v - default) / (default - min)` below the default, and `(v - default) / (max - default)` above it. Then the map of `avar` applies, a piecewise linear map. The result is rounded to F2DOT14.
- **The scalar of a region.** The product over the axes of the scalar of each axis: 1 when the peak is 0, 0 outside the start and the end, and a linear ramp from the start to the peak and from the peak to the end.
- **gvar.** For each tuple variation of a glyph, its scalar times its deltas, added to the points. A tuple with private point numbers moves only those points. The other points get the inferred deltas of the spec: for each contour, a point that has no delta gets a delta interpolated from the two nearest points that have one, in x and in y on their own. A composite glyph gets a delta for the offset of each component. The four phantom points come last, and ztk reads only the advance from `HVAR`.
- **Item variation store.** The delta of an entry is the sum of each region of its data set, the scalar of the region times the delta. `HVAR` maps a glyph to an entry through its delta set index map. A glyph past the end of the map uses its last entry.

## Tests

- `ttf.zig`: the normalized value of `wght` at 100, 400, 450, 500, 600, 700, and 900, with the map of `avar`.
- `ttf.zig`: the advance of `a`, `n`, `W`, and `0` at 400 and 700 equals the advance in `Inter-Regular.ttf` and in `Inter-Bold.ttf`. The two static files go into the test data only, from the same archive.
- `ttf.zig`: the bounds of the outline of `a`, `g`, `é`, and `W` at 400 and 700 equal the bounds in the static faces within 1 font unit. `é` is a composite glyph.
- `ttf.zig`: a cut `gvar`, a tuple count past the limit, and a delta set index past the store each give `error.BadFont` or `error.Unsupported`, and the reads stay inside the data.
- `font.zig`: `Fonts.get` for the weights 400, 500, 600, and 700 gives four fonts, and the same weight gives the same font.
- A picture test: a label at each of the four weights, in a golden file made from the new build and checked by eye against the static faces at 400 and 700.
- The time of the text path: `zig build bench` of the text before and after, with the numbers in the PR.
- The web build: `tests/web.sh` and the size check pass with the new file.

## The plan

| Step | Work | Estimate |
|---|---|---|
| 1 | `fvar`, `avar`, normalize, and the scalar of a region, with tests | 0.5 day |
| 2 | `gvar`: the tuple headers, the packed points and deltas, the inferred deltas, and composite glyphs | 1 day |
| 3 | The item variation store, `HVAR`, `MVAR`, and the device tables of `GPOS` | 0.5 day |
| 4 | `Fonts.get` and the key of the cache, the table of advances, and the swap of the files in the build and the docs | 0.5 day |
| 5 | The picture test, the time of the text path, and the web build | 0.5 day |

Each step is one PR with its tests. Step 4 changes what the user sees. Steps 1 to 3 change no picture.
