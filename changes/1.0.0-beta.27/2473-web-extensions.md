<!-- area: Web -->
- **Native commands in the web build of a Zig package** (ztk#2473): a Zig package that depends on ztk builds its own `ztk.wasm` with its commands inside, with `webBase`, `webWasm`, and `installWeb` of `build.zig`. [`docs/web.md`](docs/web.md) has the steps, and `examples/web-extension/` is a complete package.
