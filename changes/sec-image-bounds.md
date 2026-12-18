<!-- area: Images -->
- **A bad image file can no longer crash ztk or ask for gigabytes of memory.** The SVG reader refuses a number too large for its math, such as `1e999`, and holds the piece count of each curve to its range. PNG and GIF decodes stop at 8,192 by 8,192 pixels, the largest photo of `ztk::photo`. `ztk::photo resize` checks each side before its aspect-ratio math.
