# Faults of ztk against wish

The results of the comparison of ztk with wish 8.6.16 and 9.1.0 on 2026-12-22. This is a work list for ztk#2501, ztk#2503, and ztk#2504. It is on a park branch only.

| File | What | Issue | State |
|---|---|---|---|
| `callbacks/` | Scripts where a callback destroys what the command still uses | #2501 | Fixes on `park/2501-callbacks-wip` |
| `widgets.md` | Entry, listbox, menu, treeview, notebook, combobox: 19 groups, each run again in wish, with the cause, the fix, and the decisions | #2503 | No fix yet |
| `widgets-first-report.md` | The first report of these. Items 1 to 4 are in #2501 | #2503 | `widgets.md` is newer |
| `text.md` | The text widget: 19 items. Do items 2, 3, and 5 (two panics and a hang) first. Item 1 is in #2501 | #2503 | No fix yet |
| `events.md` | Geometry, bind, focus, grab: 20 items. Item 1 is in #2501 | #2504 | Fixes on `park/2504-geometry-bind-wip`, not tested in full |
| `tk9.md` | The changes of Tk 9.0 and 9.1, and what ztk has of them | #336 | A draft |

In `events.md`, items 1 to 5 and 8 to 10 ran a second time with the same result. In `text.md`, items 2 to 6 and 8 did.

Each script runs with `ztk --headless --exit-after-frames 5 --tcl 9.1 FILE.tcl` (or `--tcl 8.6`), and with `xvfb-run -a wish8.6 FILE.tcl`. `checks/` has the shortest script of the worst ones.

`image-write/` has a fake udisks2 service for the live runs of `ztk image write` (ztk#2446). It uses a plain file as the disk. The program compares the opened device with the disk, so a plain file only shows the errors; a normal write needs a local build with `plain_file = true`, which nobody commits.
