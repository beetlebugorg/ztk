<!-- area: Themes -->
- **A child with a `box-shadow` or a focus outline stays in its frame** (ztk#2578). Its ground, its text, and its own children were painted past the edge of the frame, as far as the shadow reaches. Only the shadow and the outline go past an edge now, and only past an edge that the child itself does not cross.
