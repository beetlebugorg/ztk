# Plugin Host

A text tool that runs plugins that it does not trust, each one in a child process with a compute limit, a memory limit, and only the capabilities that the app gives it.

```sh
ztk run --root .
```

Run it from this folder. `ztk run` gives the app the capabilities of `ztcl.project`: `thread`, `meter`, and `event` on top of `file`, `channels`, and `clock`. With `--root .`, a plugin with `file` reads only this folder. The same app as a script needs the flags: `ztk --allow thread,meter,event --root . app.tcl`. With no `--allow`, that start fails with `invalid command name "thread::errorproc"`. The page [Apps with plugins in a sandbox](https://beetlebug.org/ztk/usecases/plugins/) explains the code.
