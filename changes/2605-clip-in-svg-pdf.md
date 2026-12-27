<!-- area: canvas -->
- **A canvas item with `-clip` is cut in `canvas svg` and `canvas pdf` too** (#2605), and the clip item is left out. Before, both drew whole. The clips of a page of a PDF also stay in an export.
- **A wide line ends along the edge of its `-clip`** (#2605). Before, the cut went straight across the line.
