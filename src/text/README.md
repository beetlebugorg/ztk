# text: fonts and glyphs

This folder turns text into small images of glyphs at the right places. It finds a font for a name such as `Helvetica 12`, places the glyphs of a line, draws each glyph once, and keeps the images in one large picture, the atlas. It has its own TrueType reader and links no font library. On Windows, macOS, and iOS a hook asks the text engine of the system in its place.

`edit.zig` is also here. It is the model of a one-line field: the text, the caret, and the selection.

## How it works

The path of the word "Hi" in a label:

1. `paint.zig` calls `Fonts.get` (`font.zig`) with the font description and the scale of the screen. The result is a cached `Font`.
2. `shape.cached` (`shape.zig`) gives a `Run`: the glyph ids and the x position of each one, with kerning, marks, and right-to-left order.
3. `Builder.text` or one of its forms in `src/scene.zig` goes through the run. For each glyph it calls `Atlas.get` (`atlas.zig`) with the quarter of a pixel where the glyph starts.
4. For a new glyph, the atlas reads the outline (`outlineAt` in `ttf.zig`), moves its edges to whole pixels when the font settings of the desktop have hinting (`hint.zig`, `fontrender.zig`), and fills it (`raster.zig`). The image goes into a free place of the page.
5. The scene gets one quad with the place of the image. The changed part of the page goes to the renderer as a patch of the frame.

## Where to look

| To change | Open |
|---|---|
| The font that a name selects | `Fonts.get` and `parseTk` in `font.zig` |
| The installed fonts | `fontdir.zig`, and `platform/linux/fonts.zig` for the folders |
| The place of a glyph, kerning, or bidirectional text | `shape.zig`, and `arabic.zig` for the letter forms |
| A table of a font file | `ttf.zig`, `vary.zig` (variable fonts), `morx.zig` (Apple ligatures) |
| The look of small text | `hint.zig`, `lcd.zig`, `fontrender.zig` |
| Color emoji | `color.zig` |
| Text on Windows, macOS, or iOS | `platform/dwrite.zig` or `platform/macos/coretext.zig`, behind `system.zig` |
| The caret and the selection of an entry | `edit.zig` |
| A picture with a texture of its own, or a texture that the program draws | `external.zig` |

## What to watch out for

- A font file is untrusted data. Each read in `ttf.zig`, `vary.zig`, and `morx.zig` checks its offset. A bad font gives `error.BadFont`.
- The layout of `shape.zig` applies no ligatures. The text engine of a system does. The top of `ttf.zig` lists the tables that it reads. A font with CFF outlines gives `error.Unsupported`.
- The glyph page of the atlas has a fixed size. When it is full, the atlas starts one row of glyphs again and sets `restarted`, and the frame paints again. The header of `atlas.zig` has the rules. Do not keep the place of a glyph across frames without a check of `Atlas.epoch`.
- The positions in a run are device pixels. The widths that a widget reads are logical pixels.
- An index in `edit.zig` counts characters. The cluster of a glyph is a byte offset.
- With the headless backend, `ztk` uses only the built-in fonts, so its output is the same on each machine. The finder of the installed fonts is set in `src/main.zig`, on Linux with a window.

## How to test it

```sh
zig build test -Dtest-filter=text
zig build test -Dtest-filter=shape
zig build test -Dtest-filter=atlas
```

The filters `ttf`, `raster`, `hint`, `vary`, and `edit` select the other parts. The tests are in `src/tests/text.zig`, `ttf.zig`, `grapheme.zig`, and `external.zig`, and in the files here. The reference pictures are `tests/golden/text-*`.

## More

- [Variable fonts](../../docs/dev/variable-fonts.md)
- [Text from right to left in the widgets](../../docs/dev/rtl-audit.md)
- [The sources of the font code](../../docs/references/fonts.md)
