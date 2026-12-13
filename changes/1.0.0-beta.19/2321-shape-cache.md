<!-- area: Widgets -->
- **A text widget shapes a line once while it is in view.** The measure and the draw of a line of a text widget, and of other text that the paint draws a piece at a time, now go through the cache of shaped lines that labels use. A scroll shapes only the lines that come into the window, and a paint of the same view shapes none.
