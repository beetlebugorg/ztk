# Numbers for #2457 and #2458

Headless, ReleaseFast, Linux, median snapshot in ms. The host was busy
while the numbers were taken, so each has noise of up to 2 times.

| Script | beta.22 archive | main before | fixed |
|---|---|---|---|
| #2457 photo png | 54 | 749 | 32 (up to 52 under load) |
| #2457 photo fill | 17 | 69 | 24 (up to 45 under load) |
| #2458 flat | - | 15.7 | 23 (31 under load) |
| #2458 two stops | - | 22.2 | not measured quiet |
| #2458 three stops | - | 25.3 | not measured quiet |
| #2458 image | 7 on beta.22 (macOS) | 749 | 51 (under load) |

Cause: a photo of more than 32 tiles of 126 texels draws as boxes of
runs of pixels. The CPU raster lowered each box to rbox primitives with
per-pixel float coverage, for each tile that it touches.

Fix: a sharp flat box on whole pixels draws with one direct fill of its
pixels (`lower.fillWhole`), and the loop of `renderWith` goes over the
quads first, then over the bands that each quad covers.

Not met: 3 stops still cost more than 2 stops (about 1.4 times). A
gradient of 3 stops is 2 quads with a window, each with its own color
table in each tile.
