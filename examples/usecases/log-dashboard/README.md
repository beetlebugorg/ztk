# Log Dashboard

A window that follows a log file, as `tail -f` does, with filters and a live chart of the levels.

```sh
ztk --headless --root . gen-log.tcl app.log -burst 2400
ztk run --root . app.log
```

The first line writes a demo log. `ztk run` starts the project of this folder with the capabilities of `ztcl.project`: `file`, `channels`, and `clock`. With `--root .`, the file commands reach only this folder. The page [Dashboards and small tools](https://beetlebug.org/ztk/usecases/dashboards/) explains the code.
