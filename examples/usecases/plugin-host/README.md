# Plugin Host

A text tool that runs plugins that it does not trust, each one in a child process with a compute limit, a memory limit, and only the capabilities that the app gives it.

```sh
ztk --allow thread,meter,event --root . app.tcl
```

Run it from this folder. The app needs `thread`, `meter`, and `event` on top of the defaults of ztk (`ztcl.project`). With `--root .`, a plugin with `file` reads only this folder. With no `--allow`, the start fails with `invalid command name "thread::errorproc"`. The page [Apps with plugins in a sandbox](https://beetlebug.org/ztk/usecases/plugins/) explains the code.
