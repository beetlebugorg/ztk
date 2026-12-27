<!-- area: Fixes -->
- **A canvas text that the edge cuts shows its own letters while `ztk::animate -coords` moves it** (#2586). The canvas showed letters of the end place on the way: a column of digits that rolled by one line showed the next digit in the place of the first one.
- **`ztk::animate -width` gives no width below 0** (#2585). A curve that passes its end, or a spring, took the width of a canvas item below 0 on the way to 0, and an outline of one pixel showed for a moment.
