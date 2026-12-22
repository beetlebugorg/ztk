<!-- area: Web -->
- **The web build in parts** (ztk#845): `zig build wasm-split` and `ztk bundle --target web` give a smaller `ztk.wasm`, and the page loads the terminal (`ztk::terminal`, `ztcl::vt`) at its first use from `parts/`. The first download is 168 KB smaller with brotli. `zig build wasm`, the npm package, and `ztk bundle --target wasm` keep one file.
