<!-- area: Performance -->
- **A canvas with many texts draws faster on the CPU.** A frame with no window, such as `--headless` or `ztk::snapshot`, cut each glyph to each tile of the canvas. It now reads the box of the glyph first.
