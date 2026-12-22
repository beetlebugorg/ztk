# Base types and formats

This folder has the small parts that the rest of ztk shares: points and rectangles, colors, input events, key names, and the readers and writers of image files. The files here do not use widgets or the interpreter.

## How it works

Follow a PNG file into `image create photo -file logo.png`. The command is in [../image.zig](../image.zig). It gives the bytes to `decodeWith` in [../imagefile.zig](../imagefile.zig), which looks at the first bytes to find the format and calls `decode` of [png.zig](png.zig). That function checks the size, unpacks the rows, and gives back plain RGBA pixels. GIF, PPM, and SVG have their own readers here in the same way. JPEG and WebP go through C libraries ([codecs/decode.c](codecs/decode.c)), and HEIF goes to the decoder of the system, or to libheif in a build with `-Dheif` ([codecs/heif.zig](codecs/heif.zig)).

The other central file is [event.zig](event.zig). Each backend turns the messages of its system into this one `Event` union, so the core has one form for a click or a key on each platform.

## Where to look

| To change | Open |
|---|---|
| Rectangles, insets, and how a Tk color is read or written | `geom.zig` |
| A color name of Tk, such as `peach puff` | `tkcolors.zig` |
| The data that a backend can send to the core | `event.zig` |
| The name of a key in `bind` | `keysym.zig`. `x11keysyms.zig` is the long table behind it. |
| The curve of a transition, or a spring | `easing.zig` |
| Safe conversion of a number to pixels | `num.zig` |
| PNG, GIF and PPM, SVG icons, or WebP output | `png.zig`, `gif.zig`, `svg.zig`, `webp.zig` |
| The zlib compression of a PNG | `deflate.zig` |
| The numbers of `winfo atom` | `atoms.zig` |

## What to watch out for

- **Use `num.zig` for a number from a script or a file.** `px`, `pxRound`, `pxCeil`, and `pxFloor` limit a huge value, and the last three turn NaN into 0. A plain cast can stop the program.
- **An image file is untrusted input.** Check the size before you allocate the pixels, as each decoder here does.
- **`x11keysyms.zig` is generated.** Do not edit it. Make it again with `tools/gen-keysyms.tcl`.
- **The strings in an event are borrowed.** A path or a text of an `Event` is valid only until the next poll of the backend.
- **This is the lowest layer.** The rule is that it imports no other area. The image files (`Image` of the renderer) and `event.zig` (`Window` of the platform) break it today. Do not add another import from above.

## Test it

```sh
zig build test -Dtest-filter="geom:"
zig build test -Dtest-filter="png:"
```

Most files have their tests at the end, with the name of the file as the start of the test name.

## Read more

- [docs/dev/architecture.md](../../docs/dev/architecture.md): the layers.
- [docs/references/](../../docs/references): the sources of the formats and tables, and the C libraries.
