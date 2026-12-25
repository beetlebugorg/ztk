- **A label with a long text scrolls as fast as many short labels**:
  each step painted all lines of the text, also those outside the view,
  and broke the text for `-wraplength` two times. A label now paints only
  the lines near the view, and keeps its line breaks until the text, the
  font, or the width changes. A button, a menubutton, and a tab of a
  notebook paint their text in the same way.
