<!-- area: Fixes -->
- **`index @x,y` of a canvas text item follows its `-transform`.** A click on a text with a transform put the caret at the character of the place before the transform. (ztk#2483)
- **A tab in a canvas text draws an empty gap.** With a font that has no glyph for a tab, the box of a missing glyph stood at the start of the gap. (ztk#2492)
