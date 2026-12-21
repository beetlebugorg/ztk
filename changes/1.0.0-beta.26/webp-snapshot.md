<!-- area: Tools -->
- **`ztk::snapshot PATH -format webp` gives a lossless WebP, and `--screenshot FILE.webp` writes one, with an encoder of ztk (`src/base/webp.zig`) and the same bytes on each run** (ztk#1448): a window of 800 by 1280 pixels is 7 to 54 percent of the size of its PNG, and takes 15 to 22 ms to encode (ReleaseFast, Linux x86_64, 2026-12-20).
