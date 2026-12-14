- **The text of a PDF page is glyphs of the atlas.** `ztk::draw pdfpage` keeps each glyph as an outline that the drawer puts once in the glyph atlas at each size, and draws it as one quad, as the text of ztk. A turned, skewed, or stroked glyph, or one above 200 pixels, stays a path.
<!-- area: draw -->
