<!-- area: Canvas -->
- **The selection, the caret, `-underline`, and `-justify` of canvas text are right on a HiDPI screen** (ztk#2482): at a scale other than 1, a text item drew them at a part of their distance: at the scale 2, a selection of "wide" in "Hello wide world" covered "llo". A zoom of the canvas had the same fault.
