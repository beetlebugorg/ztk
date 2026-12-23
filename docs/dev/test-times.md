# The times of the unit tests

Measured for ztk#2506, work item 1 of [code-for-agents.md](code-for-agents.md). The numbers changed the plan: see "What decided the design".

## From a change to the result

One line changes in one file of the area, and the time runs until the result of the tests. Before: `zig build test` at `24d4e831`. After: `tclsh tools/test.tcl AREA`, which uses `-Dtest-fast` on this host, and the same with `-llvm`. Host: a c7a.8xlarge of AWS (x86_64 Linux, 32 CPUs), Debug, Zig 0.17.0, 2026-12-23. The runs of the five areas went at the same time, with a load average of 3 to 9 on the 32 CPUs. Each cell has rounds 2 and 3. Round 1 also compiled the code that is not in the cache.

| Area | Changed file | Before (s) | After (s) | After, with LLVM (s) |
|---|---|---|---|---|
| base | `src/base/geom.zig` | 342, 341 | 8, 12 | 6, 6 |
| menu | `src/widgets/menu.zig` | 341, 342 | 82, 81 | 106, 107 |
| canvas | `src/canvas/items.zig` | 341, 341 | 95, 93 | 121, 123 |
| textw | `src/widgets/text.zig` | 342, 342 | 86, 84 | 107, 108 |
| layout | `src/pack.zig` | 341, 341 | 87, 87 | 110, 110 |

The first round took 424 to 426 s before, and 105 s (base) to 197 s (canvas) after.

The compile of the tests with LLVM has a peak of 8 GB, and 1 GB with `-Dtest-fast` (`--summary all`).

## On a Mac

A Mac with 8 CPUs and 16 GB compiles the tests with LLVM. Other builds ran at the same time, so these numbers show only the size of the difference.

| Run | Time (s) | Load average |
|---|---|---|
| `zig build test -Dtest-group=4` of the old gate, with menu and canvas | 582 | 6 to 14 |
| `-Dtest-area=canvas` | 329 | 11 to 15 |
| `-Dtest-area=menu` | 204 | 10 to 15 |
| `-Dtest-area=base` | 21 | 11 |

The three runs of an area are from before the change of `lazy_tk` below. After it, the compiler needs 107 s in place of about 200 s for the tests of menu.

## What decided the design

- **The old gate did not keep the parts apart.** The compiler collects the tests of each file that it analyzes. The gate of `-Dtest-group` left out imports, and the app reaches most source files on its own. Group 5 has 30 tests in its file and ran 389. Groups 1, 4, and 5 ran 750, 1,196, and 389 tests on the Mac.
- **A filter of the compiler keeps them apart.** A test whose name has no filter in it is not analyzed, and code that only it reaches is not analyzed either. So `-Dtest-area=base` does not compile the app, and it needs no test root of its own. Work item 18 is not necessary.
- **A file needs an import by name.** The tests of one area reach less code than all the tests, so 5 tests of `src/errreport.zig` and `src/base/codecs/heif.zig` ran in no area at first. The test block of `src/ztk.zig` now imports each file with tests, and `tclsh tools/test.tcl -check` finds a file that is not there.
- **Half of the compile was one constant.** `zig test --time-report` gave 120 s of semantic analysis for the tests of menu, and 89 s of it was `lazy_tk` of `src/cmds.zig`, a search of the text of `tk.tcl` at compile time. It is now 8.6 s. Each build of ztk that has `src/cmds.zig` had this cost.
- **`-fstrip` gives nothing**: 161 s of CPU time against 171 s.

## What is open

- 37 tests run nowhere: only `src/main.zig` uses their files, such as `src/bundle/webcheck.zig` (14 tests) and `src/runproject.zig`. The lines `indirect` of `src/tests/areas.txt` name them.
- `zig build test` runs 2,294 tests in one process, and the run takes longer than the compile. ztcl runs its tests in shards.
- An incremental compile (`-fincremental`) was not measured.
