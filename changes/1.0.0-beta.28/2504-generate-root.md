<!-- area: Compatibility -->
- **`%X` and `%Y` of `event generate`** (ztk#2504): with `-x` and `-y`, and no `-rootx` and `-rooty`, `%X` and `%Y` are the place of the widget on the screen plus `-x` and `-y`, as in Tk. They were the corner of the toplevel less one pixel.
