<!-- area: Fixes -->
- **The underline and the overstrike of a font show in each kind of canvas text.** A text with `-spans`, a text along a path, and the PostScript, PDF, and SVG of a canvas left the lines out. A span with `underline 0` has no underline, also when its font has one. (ztk#2490)
