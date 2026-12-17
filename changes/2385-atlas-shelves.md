<!-- area: Canvas -->
- **A full glyph page drops its oldest glyphs (ztk#2385).** When the glyph atlas is full, it empties the shelf of glyphs used longest ago in place of the whole page. A zoom of 10,000 canvas text items had 2 full restarts and now has none. `ZTK_FRAME_STATS` gives the count of shelves dropped.
