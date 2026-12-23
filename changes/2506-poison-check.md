<!-- area: Tests -->
- **`zig build -Dpoison`** (#2506): a Debug build that makes each pointer
  that the code of ztk keeps over a script a fault at its first use, with
  the call that ended the memory. It found three such faults, now fixed: a
  release binding that destroys its toplevel, and `ztk::documents current`
  and `ztk::documents recent menu` with a script that replaces `focus` or
  the command of the menu.
