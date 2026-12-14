<!-- area: Tools -->
- **The check of the blocks "Set and get" runs the Zig blocks** (#1868). `tools/setget-langs.tcl` builds the Zig blocks of each widget page, runs them headless, and compares each getter with `cget` of Tcl, as it did for C, Go, and Rust. It runs Tcl at the level of libztk.
