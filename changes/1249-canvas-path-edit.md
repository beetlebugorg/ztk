<!-- area: Canvas -->
- **The commands of Tk edit a path of the canvas (#1249):** `index`, `insert`, `dchars`, `rchars`, and `imove` work on the points of a `path` item, `scale` with two factors turns an arc into curves, and a mirror also turns the axis of an arc. `postscript` writes a path with `moveto`, `lineto`, `curveto`, and `closepath` in both dialects, where it left the item out before.
