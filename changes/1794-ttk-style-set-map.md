<!-- area: API -->
- **The native API sets the state map of a ttk style (#1794).** `ttkStyleSetMap` in Zig, `ztk_ttk_style_set_map` in C, `TtkStyleSetMap` in Go, and `ttk_style_set_map` in Rust run `ttk::style map STYLE OPTION {STATE VALUE ...}`. The reader of the map is now `ttkStyleGetMap`; the old name `ttkStyleMap` stays for one release.
