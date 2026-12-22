<!-- area: Platforms -->
- **The Wayland window gets its size limits** (ztk#1031): `wm maxsize` goes to the compositor with `set_max_size`, and `wm minsize` and `wm maxsize` count the height of the drawn title bar. A window of `wm resizable . 0 0` keeps its size: its least and largest size are the current size.
