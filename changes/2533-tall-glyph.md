<!-- area: Core -->
- **A very large letter no longer stops the program** (#2533). A letter higher than 1,022 device pixels, such as one of 300 pixels on a canvas at a zoom of 8, went past the end of the glyph page. It is now left out of the picture, as a letter wider than the page is.
