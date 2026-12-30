<!-- area: Fixes -->
- **Fix a redo that deleted items of a canvas.** When a limit of the
  interpreter stopped a canvas command after its change, an undo and a
  redo deleted the items. The history now keeps their state. The undo of
  a line of which `dchars` left one point also works. (ztk#2481)
