- **canvas: errors and scripts leave the state right** (ztk#2502). After a
  subcommand that fails, `history undo` and `redo` keep the item. A
  `history clear` from a script that runs during an undo waits for its end. A
  failed `layer create` or `layer configure` changes no layer, and a failed
  `create window` lets go of the window. `ztk::canvas select -tag` during a
  drag no longer frees the tag of the drag. `xview scroll nan units` is an
  error, and `svg` and `pdf` give an error for an area out of range.
