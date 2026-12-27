<!-- area: Fixes -->
- **Fix a font with one bad glyph, which stopped the whole frame** (ztk#2485): the bad glyph draws nothing, and the rest of the window draws. Before, `frame failed: BadFont` came at each paint. A bad color image was read again in each frame, and is read one time.
