# Canvas groups in ZCV1

A group contains editable items in drawing order. Pack a single symbol once
and place copies with `bulk import`. Pack a full map layer to avoid parsing
a command for every item. A reader needs the bytes of the group and the
fonts and named resources used by the items. It never needs an SVG parser.

```tcl
canvas .source
.source create path {M0 -6 L5 4 L-5 4 Z} -fill #bd354b -outline {}
set mark [.source bulk pack]
destroy .source

canvas .map
.map layer create buoys
.map layer current buoys
.map bulk import $mark -at {120 96} -tags {buoy buoy7}
.map bulk import $mark -at {150 80} -tags {buoy buoy8}
.map itemconfigure buoy7 -fill #00785a
```

Use a binary channel to store or read the packet. The import places every
item in the current layer and assigns new ids. It checks the whole packet
and rolls back an incomplete group on an option error. The packet stores
no commands, event bindings, layers, selection, view, animation or pixels.

## Byte layout

An unsigned integer is the shortest little-endian base-128 encoding of a
32-bit value. Bit 7 of each byte tells whether another byte follows. A
literal string is a byte count followed by that many UTF-8 bytes. Three
tables start empty, one each for styles, strings and path geometry. A
reference is a one-based index into its own table. Zero introduces a
literal and adds it to that table. References always point backward.

The four ASCII bytes `ZCV1` precede the item count. Each item has the
following fields in order.

| Field | Encoding |
| --- | --- |
| Header | Unsigned integer. Shift right three for the style reference. Bits 0, 1 and 2 select tags, text and transform. |
| New style | Only for a zero style reference. One byte for the kind, one byte for the option count, then an option byte and a literal string per option. |
| Item values | A string reference for each bit set in the header, low bit first. A new string follows its zero reference. Only text items accept bit 1. |
| Geometry | For paths, a path reference and any new path. For the other kinds, a count of point pairs followed by the pairs. |

Kinds 1 through 6 are path, line, text, polygon, rectangle and oval.
The option byte is the zero-based index in `names` in
`src/canvas/packet.zig`. Its order is part of the format. An option
must occur at most once and must belong to the item kind.

## Coordinates and paths

A point has an X and a Y. The two running coordinates start at zero at
the beginning of each item's geometry. An unsigned integer gives the
encoding for each number.

* 0 precedes a little-endian IEEE binary32.
* 1 precedes a little-endian IEEE binary64.
* For any other value, subtract 2, decode ZigZag, and add the signed
  delta to that axis's running integer. Divide by 100 to get the value.

Floating point literals leave the running integers unchanged. The writer
uses a delta or a binary32 only when it preserves the input value exactly.
A running integer has magnitude at most 500,000,000. An absolute coordinate
must be finite and have magnitude at most 1,000,000,000.

A new path starts with its segment count. The first segment must be a
move. Each run has an unsigned header. The low three bits give the
operation. Shift right three and add one to get the run length.

| Operation | Data for each segment |
| --- | --- |
| 0 move | End point |
| 1 line | End point |
| 2 close | Empty |
| 3 quadratic | Control point and end point |
| 4 cubic | Two control points and end point |
| 5 arc | Flag byte, X radius, Y radius, rotation and end point |

The large arc flag is bit 0 and sweep is bit 1. Each arc starts a new
running integer at zero for the radii and rotation together. The end point
uses the path's X and Y as usual.

The reader rejects extra bytes. It charges the expanded records, strings,
options and geometry against a 128 MiB decoding budget. Each item costs at
least 512 bytes of that budget. For a large scene, encode separate groups.

## Repeated marks

The canvas keeps the original triangles for a change of scale. Small
repeated solid meshes can also share a coverage mask in the glyph atlas.
The quads still carry the color, opacity, clip and drawing order. A change
of color leaves the mask usable. An atlas restart invalidates its slots.

Run `ztk bench/canvas-symbols.tcl live` for a pan, zoom and color cycle.
Space repeats it. Escape closes the window. Add `packed` to place the
marks from a packet. The timings report the duration of Tcl's `update`.
Use a device trace to measure GPU work.
