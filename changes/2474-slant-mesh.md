<!-- area: Canvas -->
- **Slanted filled polygons draw fast again on the CPU renderer** (ztk#2474): since 1.0.0-beta.25, each tile in the bounds of a polygon was blended in full, also where the polygon covers nothing. Now the work follows the pixels that it covers. The pixels are the same.
