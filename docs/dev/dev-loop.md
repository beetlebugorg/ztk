# The fast loop: ./dev

`./dev` keeps one build process alive for a worktree, so a change compiles
only what it touches. It is for x86-64 Linux, where Zig compiles with its own
backend.

```sh
./dev run --headless app.tcl     # waits for the build of your last edit, then runs it
./dev test canvas: arabic        # the unit tests whose name has one of the texts
./dev test                       # all unit tests, in 4 processes
./dev wait                       # only the errors of the compile
./dev stop
```

The first command starts the build. `./dev help` lists the commands, and the
top of `tools/dev.tcl` tells how it works.

## What it is not for

- **A landing, a benchmark, or a release.** The program is a Debug build with
  no Vulkan. The tests of Vulkan do not run.
- **A strange result.** Zig keeps its own state from build to build, and that
  part of Zig is new. Run `./dev clean`, or `zig build`, before you search for
  a bug that only this build has.

## When it starts again

The build starts again, which takes as long as a first build, when
`build.zig` changes, when a file of `src/` is gone, and when an edit changes a
generated file. One case stays: when the import of a file goes and the file
does not, the tests of that file still run.

## Cost

Two compilers stay in memory, about 1.1 GB each. The cache in `zig-out/dev`
has about 2.5 GB. The process stops after 30 minutes with no edit and no
command.

## Times

An edit of one line needs 1.7 s from `./dev wait` to its end: the mean of 25
edits of `src/base/geom.zig` and `src/library/tk.tcl`, while the Tk suite
ran. `./dev test` runs all tests in 52 s. The first build of a worktree takes
40 to 100 seconds. Measured on 2026-12-23, Linux x86-64, 4 cores.
