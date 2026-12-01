# Log Dashboard

A window that follows a log file, as `tail -f` does, with filters and a live chart of the levels.

```sh
ztk --headless --root . gen-log.tcl app.log -burst 2400
ztk --root . app.tcl app.log
```

The first line writes a demo log. With `--root .`, the file commands reach only this folder. The app needs `file`, `channels`, and `clock`, which ztk has by default (`ztcl.project`). The page [Dashboards and small tools](https://beetlebug.org/ztk/usecases/dashboards/) explains the code.
