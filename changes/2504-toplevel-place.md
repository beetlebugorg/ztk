<!-- area: Compatibility -->
- **The place of a toplevel in `winfo geometry` and `<Configure>`** (ztk#2504): `winfo geometry` of a toplevel, and `%x` and `%y` of its `<Configure>`, give its place on the screen, as `winfo x` and `winfo y` do. They were 0 on each platform.
