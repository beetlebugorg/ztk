<!-- area: Canvas -->
- **A stroke inside or outside of a canvas shape (#1256):** the item option `-strokealign center|inside|outside` and the `align` of a layer of `-strokes` draw the stroke of a closed shape on one side of its outline, in each renderer and in `svg`, `pdf`, and `postscript`. `bbox`, `find`, and the pick follow it. A layer with no `align` has the `-strokealign` of the item.
