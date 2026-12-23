<!-- area: Compatibility -->
- **The content of a frame inside a later container** (ztk#2504): a frame that `pack`, `grid`, or `place` puts with `-in` into a container made after it shows its content at the first update. The content had no size and stayed hidden until another change of the layout.
