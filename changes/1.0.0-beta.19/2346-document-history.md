<!-- area: ztk::document -->
- **A document counts its changes.** `NAME change done|undone|redone|cleared` counts the changes of an app with its own undo stack, as NSDocument does: an undo back to the last save clears the mark of the title, and a redo sets it again. `modified 0` makes a save point (ztk#2346).
- **`-history` follows an undo stack with no script.** `ztk::document create doc -history .t` gives the modified state from the undo stack of a text widget or the history of a canvas: each edit, undo, and redo marks or clears the title.
