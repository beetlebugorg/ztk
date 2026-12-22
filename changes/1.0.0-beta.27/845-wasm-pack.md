<!-- area: Web -->
- **A smaller ztk.wasm** (ztk#845): the build runs the tool `wasm-pack` of ztcl after the link. The file is 10,855,390 bytes in place of 11,319,984, and 3,859,015 in place of 3,900,472 with gzip, with the same instructions (2026-12-21). `tools/wasm-size.tcl check` fails when the file grows past its budget.
