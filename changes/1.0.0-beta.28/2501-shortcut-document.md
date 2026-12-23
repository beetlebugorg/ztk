<!-- area: ztk commands -->
- **`ztk::shortcut add` keeps a command value** (ztk#2501): a callback of the C API works as its `-command`, and a second `add` of the same action frees the old one. Before, the action failed with an invalid command name.
- **A `ztk::document create` that fails gives the close button back** (ztk#2501): after an error in `wm`, the close button of the window did nothing.
