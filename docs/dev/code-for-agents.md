# Code for agents: tests by area, a debug check for scripts, a script token

For the agent that does the work. Trees read: ztk at `ed478d81` (beta.27), ztcl at `31e116b1`, branch `origin/park/2501-callbacks-wip2` (19 commits), the comments of the agents. I built nothing in the trees. "Proved" means a file, a log line, or a probe that I ran. "Guess" means not measured.

## 0. The plan in short

1. Tests by area: a named comptime gate (`-Dtest-area=NAME`) on the one test root, a tool that picks the area from the changed files, and a no-LLVM test build on x86_64 Linux. The full set stays the gate of a land.
2. A debug check, **shake**, first: after each script that host code starts, a test build moves the memory that a script can free and poisons the old place. No caller changes.
3. A **hostile table** test for the faults that shake cannot see (a dead widget, a stale index).
4. Then the type: a **script token** (`Script`). Only the token can run a script, and a call through it gives `null` when the widget is gone. A small lint works on the token.
5. Comments: only `/// On error:`. The token gives "runs a script"; no hand-kept list.

## 1. Tests by area

### 1.1 How it is now (proved)

ztk:
- One test binary. Root `src/ztk.zig`; `build.zig:1335` (`addTest`), plus the `raster` module (`build.zig:1344`).
- `src/tests/` has 128 files, 42,911 lines. A run has about 1,596 tests (`ztk-shortcut.land.log:3`).
- `-Dtest-filter=TEXT` goes to `.filters`. `-Dtest-group=1..5` is a comptime gate on the `_ = @import(...)` lines of 5 `test` blocks (`src/ztk.zig:257-620`). It exists for memory, not for areas.
- The lander runs `zig build test` for each change: `variable always {build unit repo}` (`tools/land.tcl`). The area table there selects only the other checks (cli, site, web, speed).
- On Linux the default test build uses LLVM: `use_llvm = libc_on or ...`, and `libc_on = vulkan_on or ...` (`build.zig:487-489`). Vulkan is on by default on Linux. So `-Dvulkan=false` on x86_64 Linux should already give the self-hosted backend. Not run by me.
- The import graph has one cycle of 75 files: `app.zig` imports the widgets (`docs/dev/architecture.md`). The harness makes an `App`, so each test binary reaches almost all code that is not a test.

ztcl:
- One main test binary. Root `src/ztcl.zig` with one `test` block of imports (line 283 on), 39 `src/*_tests.zig`. The runner `tools/build/test_runner.zig` has `--shard=K/N` and `--filter=TEXT` (lines 44-65). `build.zig:248`.
- Some parts have their own test binaries already: pdf, inflate, html, tls, aio, `vm/pgp.zig`, `image/verity.zig` (`build.zig:262-303`, 1152).
- `./dev check run -changed origin/main` picks checks by area (`tools/dev/check/areas.tcl`). An area has `-roots`, and its paths are the files the roots reach by `@import`. The check `unit` of area `core` is `zig build test` whole (`tools/dev/checks/core.tcl:147`). There is no `./dev test`.

### 1.2 Times (from the logs; all hosts are macOS arm64, LLVM)

| What | n | min / median / max (s) | Evidence |
|---|---|---|---|
| ztk lander `unit` | 7 | 435 / 459 / 840 | `ztk-watch.land.log:3,13`, `landrel.log:4`, `pw2.log:9` |
| ztk lander `build` | 11 | 64 / 180 / 736 | `ztk-access.land.log:2`, `pw2.log:20`, `land2480.log:2` (cache miss) |
| ztcl lander `unit` | 4 | 994 / 1052 / 1539 | `ztcl-opendir.land.log:16`, `ztcl-n1272/.git-build.log:5` |
| ztcl, run of one shard with a filter | 1 | 6.6 real | `ztcl-n566/.git-build.log:1-6` |
| ztk full land, no site | 2 | 977 to 1280 | `pw2.log:8-18`, `landrel.log:3-12` |

- Same log, same change: ztk `build` 73 s, `unit` 459 s (`ztk-watch.land.log:2-3`). A second run with no change: 78 s and 448 s. So the test step does not come from the cache, and it costs about 6 times the program.
- The logs do **not** show: compile time apart from run time, MaxRSS, any `-Dtest-group` run, any Linux or x86_64 time.
- From the agents, not in a log: one test with `-Dtest-filter` takes 3 to 4 min and 7 GB with LLVM; the x86_64 backend takes 84 to 90 s and 1.7 GB. `AGENTS.md` of ztk says 7.7 GB for the test compile (ztk#927).
- Guess: of the 459 s, 180 to 240 s is the LLVM compile of the one binary, and the rest is the run of 1,596 tests on one process. Work item 1 measures it.

### 1.3 Probes that I ran on this Mac (arm64, Zig 0.17.0, a one-line test file)

| Command | Result |
|---|---|
| `zig test t.zig -fno-llvm -target native --test-no-exec` | 139 s, then the compiler ended with a signal. The self-hosted arm64 backend is not usable here. |
| the same with `-target x86_64-macos` | Compiles in 13 s (first run). The test program under Rosetta did not end in 3.5 min; I stopped it. One try, cause unknown. |
| the same with `-target x86_64-linux` | Compiles in 3.9 s. It cannot run on macOS. |

So a Mac on arm64 can do two things today. (a) Compile the tests for `x86_64-linux` with no LLVM as a fast compile check with no run. (b) Run the area gate with LLVM. A Linux VM on the Mac with an x86_64 emulation is a guess that I did not test.

### 1.4 The change

**A. Name the gate.** Replace the numbers of `-Dtest-group` with names.
- `build.zig`: option `-Dtest-area=NAMES` (comma list, default all). Keep `-Dtest-group=N` as a list of areas, so CI does not change.
- New `src/tests/areas.zig`: one table, area -> the files with its tests (the `src/tests/*.zig` files and the source files whose `test` blocks count). `src/ztk.zig` loops over it with `inline for` in one `test` block in place of the 5 blocks.
- Areas: those of `tools/modmap.areas` (base, sys, text, style, scene, render, core, platform, ttk, canvas, terminal, cmds, debug, bundle, api), and `widgets` split by widget: menu, textw, entry, listbox, and the rest.
- Honest limit: an area binary still compiles the code that is not a test, because the harness reaches it. The gain is the tests of the other areas: not compiled and not run. A new root file gives the same compile set as the gate, with more files to keep. So the gate is the smallest change. The agents want "a compile unit, not a filter": a comptime gate is one. `-Dtest-filter` is not.

**B. True units for the leaf areas.** `base/`, `css/`, `sys/`, `text_widget/buffer.zig`, and the pure files of canvas (`spatial.zig`, `xform.zig`) import no `app.zig`. Give each its own test root as `raster` has (`build.zig:1344`). These compile in seconds. Do this after A, one area per commit.

**C. No LLVM for tests on x86_64 Linux.** `build.zig`: option `-Dtest-fast`. It sets Vulkan off for the test module and `use_llvm = false` on the test compile. It fails with one line on another target. One LLVM run stays the gate of a land. The agents say this build found a garbage field that LLVM let pass, so it is a second check, not only a fast one.

**D. One command.** ztk has no `./dev`. Add `tools/test.tcl`:

```sh
tclsh tools/test.tcl                 # the areas of the files changed since origin/main
tclsh tools/test.tcl canvas          # one area
tclsh tools/test.tcl canvas "undo"   # one area, tests with this text
tclsh tools/test.tcl -why src/canvas/history.zig
tclsh tools/test.tcl -all            # the land gate: zig build test
```

It reads `src/tests/areas.zig` for file -> area, adds `-Dtest-fast` on x86_64 Linux, runs under the memory cap, and prints only the failed test names and the last lines. A file in no area selects all, as `land.tcl` does. The lander keeps `zig build test`.

**E. ztcl: `./dev test TEXT`.** New `tools/dev/test.tcl`, one row in `./dev help`.
- `src/ztcl.zig`: the same gate, `-Dtest-area=NAME`, table in `src/test_areas.zig`. First areas: chan (`chan*.zig`, `chanreentry_tests.zig`), interp, vm+jit, file, socket, event, modules, shell, capi.
- TEXT is an area, a path (area from the table), or text of a test name (`grep 'test "…TEXT'` gives the files, and they give the area).
- It builds `zig build test-area -Dtest-area=A`, installs the binary to `zig-out/test/ztcl-test-A`, and runs it with `--filter=TEXT`. The runner has that flag already.
- It prints each failed case by name. The agents say the FAIL line of a check prints only the last line of the program.

### 1.5 Expected gain (guess until item 1)

| Case | Now | After |
|---|---|---|
| ztk, one widget area, Mac LLVM | 435 to 840 s | 120 to 200 s (the program compile plus one area) |
| ztk, one area, x86_64 Linux, `-Dtest-fast` | no log | 60 to 100 s (agents: 84 to 90 s for all types) |
| ztk, leaf area with its own root | 435+ s | under 20 s |
| ztcl, `./dev test chan` on a Mac | 994+ s | 100 to 250 s |
| Memory of the test compile | about 7 GB | 1.7 GB with `-Dtest-fast` (agents) |

## 2. Script-safe code

### 2.1 What is there (proved)

- `App.enter`/`leave` (`src/app.zig:1011-1022`): a depth count. A destroyed widget stays on a dead list until the outermost `leave`. 74 calls of `app.enter()`. So a `*Widget` is safe memory inside `enter`. It can be dead: `w.alive()`, 266 uses.
- Not pinned: `w.data` (a `wm forget` drops it), and each thing below it. Menu entries are `ArrayListUnmanaged(Entry)` (`menu.zig:191`). Treeview items are `*Item` nodes in a map, with `hover: ?*Item` and `enter_cell` (`treeview.zig:234-254`). Text embeds are `*Embed` in a list (`text.zig:148`). Option strings are owned slices.
- Scripts start from host code in many ways: about 197 `it.eval*` calls, 23 `varlink.write`, 28 `setVar`, 34 `getVar` (read traces), 5 `bind.run*`. There is no one door.
- `Widget.live()` (commit `a85a6fe7`) is `alive and data != null`. It is on the park branch only.

### 2.2 The debug check first: shake

Goal: a test with a harmless callback (`-command {set x 1}`) fails when the code holds memory over that callback. No test needs a script that deletes.

How:
1. ztcl gets one hook, in safe builds only: `Interp.after_host_eval: ?*const fn (*Interp) void`. It runs when a script that host code started returns: at the end of the public `eval`, `evalScript`, `evalWords*` (`src/interp/eval.zig:43,286`, `src/interp/call.zig:191-217`) when the caller is host code, and after the traces of a variable that host code read or wrote. This is the only way with no caller change, because ztk has no one door.
2. New file `shake.zig` in ztcl, exported as `ztcl.shake`, so both repos use it:
   - `shake.list(gpa, &list)`: new buffer of the same capacity, copy, fill the old with 0xAA, free it.
   - `shake.owned(gpa, &slice)`: the same for an owned `[]u8`.
   - `shake.fields(gpa, ptr)`: comptime walk of a struct. It moves each `ArrayListUnmanaged`, each hash map (clone, then free the old), and each `[]u8` field. Rule to check in each class: a `[]u8` field is owned, a `[]const u8` field is not moved unless `pub const shake_owned` names it.
   - `shake.block(gpa, T, &ptr)`: moves a whole heap struct.
3. ztk sets the hook in the test harness (`src/testing.zig`). The hook walks the live widgets. A class opts in with one line (`pub const shake = .{ .data = Data }`), and can give `fn shakeNodes(w)` to move its nodes and fix the links (treeview items, text embeds, canvas items).
4. Poison is 0xAA. A stale pointer field gives a segfault at 0xAAAA…, a stale length gives a bounds panic, a stale enum gives a safety panic. A stale bool or small integer can pass. If that shows up, version 2 puts the moved blocks on their own pages and uses `mprotect`.

Cost:
- Edit: `shake.zig` about 150 lines, the hook about 15 lines in ztcl, 1 to 3 lines per class, 20 to 40 lines per class with nodes. No caller changes.
- Run: one walk of the widget data after each host eval. Guess: 10 to 30 % more test run time. Off in the program builds. A test turns it off with `h.shake = false`.
- Risk: a class that stores a pointer into its own data (a timer context, a link to a field) breaks when the block moves. That is a finding too. Start each class with the lists and strings only, and add `shake.block` when it passes.

**Where I disagree with the agents on "about 12 of 20".** I count 3 to 4 with the generic moves and 7 to 8 with node hooks. Four of their twelve are not stale heap memory:

| Commit | Fault | Shake | Hostile table (2.3) | Token (2.4) |
|---|---|---|---|---|
| 750454a7 menu entry id | `*Entry` in a list over a trace | yes (list) | yes | lint |
| 3e2f1391 menu invoke, paint | `*Entry` over a trace | yes (list) | yes | lint |
| ffac8c41 text dump | tag, mark, embed lists over `-command` | yes (lists; names need `owned`) | yes | lint |
| 1f87f2d1 frame after Map | window state over a binding | yes, if `Top` is in the walk | yes | `null` result |
| ea40f8c1 treeview Leave | `*Item` over a binding | with the node hook | yes | lint |
| de5cb9ed treeview sort | `*Item` array over `-command` | with the node hook | yes | lint |
| 8862cec6 text embed | `*Embed` over an Unmap binding | with the node hook | yes | lint |
| e71a991c listbox name | owned string over a trace | yes (`owned`) | yes | lint |
| 77213091 text undo | a stack address parked in a heap list | **no**: the stack does not move | yes | no |
| b0a74e8b warp | a dead widget read; its memory is pinned | **no** | yes | **compiler** (`null`) |
| 82bb219f text delete | a stale range after a Destroy binding | **no**: an index, not a pointer | yes | no |
| a971bc20 document | "remove the last one": a stale index | **no** | yes | no |
| 7acd2be2 ttk validate | stale index and length | no | yes | no |
| 9a4034d7 wm manage twice | re-entry logic | no | yes | no |
| d103cd6e one manager | ownership logic, no script | no | no | no |
| 8e91a8a1 trace error | error path | no | no | `On error:` line |
| d7f3fdd1 clone loop | logic | no | no | no |
| dfaf489a shortcut errdefer | double free on a failed allocation | no (a failing allocator finds it) | no | `On error:` line |
| a85a6fe7 `live()` | helper, no fault | | | |

Their view was "not measured", and so is mine. Item 6 measures it: revert each fix on a scratch branch with shake on and count the red tests.

### 2.3 The hostile table

Shake cannot see a dead widget or a stale index. A table test can. New `src/tests/hostile.zig`: rows of {class, how to make it, each way it runs a script (`-command`, a variable trace, a binding, validation, `-xscrollcommand`), each hostile act (`destroy .w`, delete all entries or items, configure the option again, `wm forget`)}. The test makes each pair, fires the callback, and passes when nothing crashes and `debug.checks` is clean. About 150 lines and the table. It would have found the 14 rows marked "yes" above with no hand-written case, and a new widget adds one row.

The agents also ask for a helper that runs a new test on the old source and prints the error ("2 of 14 tests were red for the wrong reason"). Add it to `tools/test.tcl`: `-on REV AREA TEXT` checks out the `src/` files without tests from REV into a temp worktree, keeps the new test file, and prints the failure.

### 2.4 The type: three designs

**A. Script token.** `pub const Script = struct { app: *App }`. Only `app.enter()` makes one (it returns the token; `defer sc.leave()`). The only way to run a script is a method of the token: `sc.eval`, `sc.evalWords`, `sc.setVar`, `sc.getVar`, `sc.runBinding`. A function that can run a script takes `sc: Script`.
- The compiler catches: a script run from a function with no token (the argument is missing). So "runs a script" is in the signature, and it is always true.
- The form `sc.run(w, words) ztcl.Error!?Value` gives `null` when `w` is not live after the script. The caller must unwrap it, so the compiler forces the decision that `b0a74e8b` forgot.
- The compiler does **not** catch a pointer held over the call. Zig has no borrow check.
- The lint becomes simple and local, because a call with `sc` in its arguments is a script call. It needs no call graph and no types. Rule 1 (signature): a function with a `Script` parameter takes no pointer or slice other than `*Widget`, `*App`, `[]const Value`, and types on an allow list. Rule 2 (body): a local set before a call with `sc` and read after it must come from `dupe`, a number, `w`, or `app`; else set it again or mark it `// held: reason`.
- Run cost: one pointer argument. Edit cost: thread `sc` through each function on the path; the compiler lists them. Readable: `refresh(sc, w)` says what the agents miss in `refresh`, `apply`, `boxOf`, `reportViews`, `read`.

**B. Handles with a generation.** A slot map for entries, items, embeds, and tags. Code holds `Handle(T)`, and `get(h)` gives `?*T`.
- Catches in a release build too: a stale handle gives `null`, no crash.
- The pointer from `get` can still be held over a script. Strings and list slices are not covered. Each container changes, and the treeview and the text share nodes between peers. Highest edit cost. A handle of 8 bytes and one check per `get`.
- The fixes of #2501 already moved this way by hand where it paid (the key of a menu entry, the ids of the treeview sort, the position of the dump).

**C. A stamped borrow.** `Held(T) = struct { raw: T, epoch: u32 or void }`. A global count goes up at each script. `h.get()` asserts the stamp in safe builds.
- Catches each held pointer or slice on any test that goes through the path, without a class hook.
- Each use site changes (`en.get().kind`), and each lookup function changes. Zero cost in release. Hard to read, and a raw pointer from `get()` can still escape.

| | Faults of #2501 caught (of 18) | Edit | Run | Read |
|---|---|---|---|---|
| A token + `null` + lint | 1 by the compiler, 8 by the lint, 2 by `On error:` | medium, compiler-guided | 1 argument | best |
| B handles | 7 as `null` in place of a crash; the logic stays | high | 1 check per `get` | fair |
| C stamped borrow | 8 in debug | high, each use site | none in release | worst |
| shake + hostile table (2.2, 2.3) | 8 + 6 in tests | low, no callers | tests only | no change |

**Choice: A, on top of shake and the hostile table.** Shake and the table find the faults with the tests. The token makes the next one hard to write and makes the lint possible. C does what shake does, with a cost at each use site. B is the right *fix* for one container when the lint fires (hold an id, find it again, copy the strings), not a rule for all code.

### 2.5 One real function: `apply` of `src/canvas/history.zig:241`

Before (cut): `d` and `sel_tag` live over up to 5 evals. `e.tag` is the fault the agents found after 14 fixes.

```zig
fn apply(w: *Widget, it: *ztcl.Interp, id: u32, s: ?Snap) ztcl.Error!void {
    const d = canvas.dataOf(w);
    ...
    const sel_tag: ?[]const u8 = if (d.editor) |e| e.tag else null;   // owned by the editor
    defer if (sel_tag) |t| keepSelection(w, it, id, t, was_sel);      // read after the evals
    ...
    _ = try eval(it, words.items);                                    // can free e.tag, d, st.opts
    if (st.below == 0) { ... } else if (d.store.get(st.below)) |b| if (!b.deleted) { ... };
}
```

After:

```zig
/// On error: the item has the state that the last finished step gave it.
fn apply(sc: Script, w: *Widget, id: u32, st_in: ?Snap) ztcl.Error!void {
    const a = sc.alloc();
    const st: ?Snap = if (st_in) |x| try x.dupe(a) else null;        // the history can drop its record
    const sel_tag: ?[]const u8 = if (canvas.dataOf(w).editor) |e| try a.dupe(u8, e.tag) else null;
    ...
    _ = (try sc.run(w, words.items)) orelse return;                   // null: the canvas is gone
    const d = canvas.dataOf(w);                                       // read again after the script
    if (st.?.below == 0) { ... } else if (d.store.get(st.?.below)) |b| if (!b.deleted) { ... };
}
```

With shake, the old form fails on the undo tests that exist: `Editor.tag` is a `[]u8` field, so it moves after the first eval. The lint flags `d` and `sel_tag` in the old form. `s: ?Snap` holds slices that the history owns, so a script that clears the history may free them. I did not prove that fault; shake on `History` will show it.

### 2.6 Pilots and order

Land `park/2501-callbacks-wip2` first. Its `src/tests/callback.zig` is the set that proves shake.

1. Shake in ztcl and the harness of ztk, then the menu (3 faults, lists only, no open branch but `land/726-menu-inset`, which is small).
2. ztcl `chan.zig`. `fillMore` (line 642) holds `c.rbuf.unusedCapacitySlice()` over `f.read`, and `flushOut` (line 579) passes `c.wbuf.items` to `f.write` (line 596). Both can run a script of a reflected channel or a transform. Fix form, the rule of the agents ("a layer never sees a channel buffer"): take the buffer out of the channel for the call (`var buf = c.wbuf; c.wbuf = .empty; defer put back or merge`), set `c.busy_out`, and give the layer `buf.items`. In safe builds call `shake.list` on `rbuf` and `wbuf` after each `f.read` and `f.write`. Check: `src/chanreentry_tests.zig`. It is not in the tree at `31e116b1`; take it from the branch of the agents.
3. Canvas `editor.zig` (487 lines) and `history.zig` (416 lines): the token pilot. Wait for the open canvas stack: `swarm/1243-canvas-groups-*`, `land/2375-canvas`, `land/1267-canvas-artboard`, `park/1453-canvas-sheet`.
4. Then, with shake first and the token second in each: treeview (node hook), listbox and entry (traces, validation), `app.zig` frame and `wm.zig`, `dispatch.zig`.
5. The text widget last. Open now: `swarm/1259-text-spans-*` (7 branches), `swarm/1055-1043-1035-text-*`, `swarm/1260-text-along`, `park/2387-text-locale*`.

## 3. Contracts

- One comment form only: `/// On error: <what is true>.` on a `pub fn` that returns an error and changes state. Example: `/// On error: the entry stays in the menu, and no variable is linked.` No `runs-script`, `frees`, or `invalidates` lines: the token, shake, and the lint hold those, and a comment goes stale.
- Who checks it. Presence: `tools/check-repo.tcl` (ztk) and the check `repo` of `./dev check` (ztcl) fail a converted file with a `pub fn` that has `sc: Script`, an error union, and no `On error:` line. Truth: a test with `std.testing.checkAllAllocationFailures` or a script that fails, named in the commit. A tool cannot prove the sentence.
- "Can run a script", derived. After a file has the token: a function has `sc: Script` or it cannot. `tools/modmap.zig --only scripts` lists them from the AST. Before that: the same tool builds a call graph by name from the roots (`eval*`, `evalWords*`, `setVar*`, `getVar*`, `varlink.write`, `varlink.read`, `bind.run*`) and prints `zig-out/scripts.tsv` (file, function, the root it reaches, the path). It is not in git. It is approximate: `register` is in 24 files, and calls through a class table (`configure`, `subcommand`) count as "can run". Use it to order the work, not as a gate.
- A second lint that is a plain `grep`: `it.eval`, `evalWords`, `setVar`, `getVar` in a converted file outside `Script`, and `Script{` outside `app.zig`. The list of converted files is in the tool and only grows.

## 4. Where I disagree with the comments of the agents

1. "12 of 20 by a debug check": 3 to 4 generic, 7 to 8 with node hooks (table in 2.2). `77213091`, `b0a74e8b`, `82bb219f`, `a971bc20` are a stack address, a dead widget, and two stale indexes. Hence the hostile table.
2. "The area must be its own compile unit": yes for leaf areas. For a widget area a new root compiles the same code as a comptime gate, because the harness reaches the whole App. Do the gate first, and break the 75-file cycle (phase 3 of #304) only if item 1 shows that the program compile is the larger part.
3. "No change at the callers": true in ztk, but it needs one hook in ztcl.
4. "The check before the type": agreed for order. The check alone finds faults only where a test runs a callback. The token is still needed for the new code of tomorrow.
5. "Prefix `register`, `measure`, `deinit`": not now. A file-qualified name works with `ztcl code def` and the AST tool. It is a large rename with conflicts in each open branch.
6. Agreed with no change: no line limit, split at the end of a test area; one test file per source file for canvas after its stack lands; `gcAlloc`/`nowAlloc`; skip with a reason when the host lacks a tool; no `undefined` start value for a struct that a caller fills in part.

## 5. Work items, in order

Each is one agent and one branch. "Check" is the command that proves it.

| # | Repo | Item | Files | Check |
|---|---|---|---|---|
| 1 | both | Measure: compile and run apart, MaxRSS, LLVM and `-Dvulkan=false`, on x86_64 Linux and on a Mac. Write the table. | `docs/dev/test-times.md` | `zig build test --summary all` output in the page; the numbers replace 1.5 |
| 2 | ztk | Named gate `-Dtest-area`; `-Dtest-group` maps to it | `build.zig`, `src/ztk.zig`, new `src/tests/areas.zig` | the sum of the test counts of all areas equals the count of `zig build test`; a file in no area fails a test |
| 3 | ztk | `-Dtest-fast` | `build.zig` | on x86_64 Linux `zig build test -Dtest-fast -Dtest-area=menu` passes with no LLVM step in `--summary all`; one line of error on a Mac |
| 4 | ztk | `tools/test.tcl` with `-why`, `-all`, `-on REV` | `tools/test.tcl`, `AGENTS.md` row | `tclsh tools/test.tcl --self-test`; `-why src/widgets/menu.zig` prints `menu` |
| 5 | ztcl | `./dev test TEXT` and the gate | `build.zig`, `src/ztcl.zig`, new `src/test_areas.zig`, new `tools/dev/test.tcl`, `docs/dev/dev-tool.md` | `./dev test chan` runs only chan tests; a failed case prints its name; all areas sum to the full count |
| 6 | ztk | Land `park/2501-callbacks-wip2` | as on the branch | `tclsh tools/land.tcl -dry` |
| 7 | ztcl | `shake.zig` and the hook `after_host_eval` | new `src/shake.zig`, `src/interp/eval.zig`, `src/interp/call.zig`, the trace code, `src/ztcl.zig` | unit tests of `shake.list`, `fields`, `block`; the hook does not exist in ReleaseFast (a comptime test); the suite count does not drop |
| 8 | ztk | Shake in the harness; menu opts in | `src/testing.zig`, `src/widget.zig`, `src/widgets/menu.zig` | on a scratch branch revert `750454a7` and `3e2f1391`: a test goes red with a harmless trace; main is green |
| 9 | ztk | Measure shake on #2501: revert each fix, count the red tests, fill the table of 2.2 | `docs/dev/shake-2501.md` | the page has one row per commit with the test name |
| 10 | ztk | Hostile table | new `src/tests/hostile.zig`, `src/tests/areas.zig` | red on the reverted `b0a74e8b` and `82bb219f`; green on main |
| 11 | ztcl | chan pilot: take the buffer out, `busy` flags, shake after each layer call | `src/chan.zig`, `src/chanxform.zig`, `src/chanrefl.zig`, `src/chanreentry_tests.zig` | `./dev test chan`; the 5 faults of the agents go red before the change with shake on; `./dev suite run` for the io files |
| 12 | ztk | `Script` token and `sc.run` in core; `enter` returns it; old calls stay | `src/app.zig`, new `src/script.zig` | unit tests: `sc.run` gives `null` after `destroy`; no caller changed |
| 13 | ztk | Token pilot on canvas (after its stack lands) | `src/canvas/editor.zig`, `src/canvas/history.zig`, callers in `src/canvas/subcommands.zig` | `tclsh tools/test.tcl canvas`; `grep -n 'it\.eval' src/canvas/editor.zig src/canvas/history.zig` is empty |
| 14 | ztk | The lint: signature rule, local rule, the two greps, `--only scripts` | `tools/modmap.zig`, `tools/check-repo.tcl` | `zig test tools/modmap.zig` with a red and a green sample of each rule; clean on the pilot files; it flags the old `apply` |
| 15 | ztk | `On error:` rule for converted files | `tools/check-repo.tcl`, `WRITING.md` | the check fails on a sample with no line |
| 16 | ztk | Shake, then token: treeview (node hook) | `src/ttk/treeview*.zig` | reverted `ea40f8c1` and `de5cb9ed` go red |
| 17 | ztk | Shake, then token: listbox, entry | `src/widgets/listbox.zig`, `entry.zig`, `src/varlink.zig` | reverted `e71a991c` goes red; the hostile table is green |
| 18 | ztk | Leaf test roots: base, css, sys, text buffer | `build.zig`, `src/tests/areas.zig` | `tclsh tools/test.tcl base` under 20 s |
| 19 | ztk | Text widget: shake with the embed hook, then the token (after its branches land) | `src/widgets/text*.zig`, `src/text_widget/` | reverted `8862cec6` and `ffac8c41` go red |

Items 1 to 5 and 6 to 8 can run at the same time. 13 waits for the canvas stack, 19 for the text branches.

## 6. What I am not sure of

- The split of compile and run in the 459 s (ztk) and the 1,000 s (ztcl). The whole of 1.5 is a guess until item 1.
- That `-Dvulkan=false` alone gives the self-hosted backend for the ztk tests, and that the 84 to 90 s of the agents was that build.
- That the gate of `-Dtest-group` keeps the `test` blocks of source files out of a part: a source file that the harness reaches may bring its tests. Item 2 counts them.
- The right place of the hook in ztcl. I read the names of the entry points, not the bodies. "The caller is host code" may need a depth test that I did not design.
- That 0xAA poison fails loudly enough. If item 9 shows silent passes, use the page form.
- The cost of the node hooks (treeview, text, canvas items). They are code that can be wrong.
- Whether `Snap` in `history.apply` is a real fault.
- The Rosetta run: one try, one hang.
