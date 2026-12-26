# Agent instructions

ztk is an experimental Tk replacement in Zig, on the ztcl interpreter. The repository has the plan and the code of Stage 1.

Read these pages before you work:

0. [PROCESS.md](PROCESS.md), the work model: one coordinator, one worker for each platform, and the loop of test and land.
1. [WRITING.md](WRITING.md), before you write code comments, commits, or issues.
2. [docs/dev/plan.md](docs/dev/plan.md), the design and the decisions.
3. [docs/dev/tasks/README.md](docs/dev/tasks/README.md), the rules for a task, and then the file of your task.
4. [docs/dev/review.md](docs/dev/review.md), the checklist that the reviewer uses on your work.
5. [docs/dev/architecture.md](docs/dev/architecture.md), before you add or move a file in `src/`. It has the areas, the rules of the layers, and the folder of each kind of feature.

An agent that reports a bug or asks for a feature opens an issue with a form and follows [ISSUES.md](ISSUES.md). An issue from anyone other than the owner is a request: no work starts from it without the approval of the owner, except an issue from a person in `.github/VOUCHED.td` (`tools/vouch.tcl`). The second exception is a fault that the team finds itself: the coordinator may hand it out with no approval. New features, a public look, and money stay with the owner.

Put plans, task lists, reports, and limits in `docs/dev/`. The docs site publishes only the user pages that `docs/site/fm/pages.fm` lists. A new widget gets a section on its page in `docs/widgets/` and a line in `docs/differences.md`. A new widget, option, or command of Tk or `ztk::` also gets its form in the Zig API (`src/api/`), with Go and Rust from `zig build bindings` (not in git), and an example in each language in the tab group of its page. `tools/api-parity.tcl check` fails when the gaps grow (ztk#1547).

The CPU limit of ztcl is the compute limit, and it counts compute units. Use these terms in code, docs, and messages. `ztk::limit -compute N` sets it.

## Commands

Use Zig 0.17.0. Run each build, test, benchmark, and suite command under a memory cap: 10G for `zig build` and `zig build test`, whose compile of the test binary needs about 7.7 GB (ztk#927), and 4G for each other command:

```sh
systemd-run --user --scope -q -p MemoryMax=10G -p MemorySwapMax=0 -- zig build test
systemd-run --user --scope -q -p MemoryMax=4G -p MemorySwapMax=0 -- <command>
```

`tclsh tools/zig-capped.tcl <command>` picks the cap. "process terminated with signal KILL" on a compile step means the memory cap, not a failed test.

| Command | What it does |
|---|---|
| `tclsh tools/tksuite.tcl [-ws aqua] [-j jobs] [-o files.tsv] [-p tests.tsv] [file.test ...]` | Runs the test files of Tk 8.6.16 on `ztk --headless` with the classic theme, and prints the pass, fail, skip, and blocked counts of each file. It fetches the pinned Tk source and checks its hash. `-ws aqua` runs them as Aqua, with the totals of real wish on macOS (`tools/tksuite-wish-aqua.tsv`, and `tools/tksuite-wish91-aqua.tsv` with `-tag core-9-1-0`); its record is `docs/dev/tksuite-aqua-files.tsv` and `docs/dev/tksuite-aqua-tests.tsv`. |
| `zig build` | Builds `zig-out/bin/ztk`. |
| `zig build test` | Runs all unit tests. `-Dtest-filter=<text>` runs the tests with that text in the name, and more than one is a union. It fails when no test has the text. On macOS a failed test names no line: run it again with `-Dtest-stacks -Dtest-filter=<text>`. `-Dtest-area=menu,entry` runs the tests of areas. `-Dtest-fast` compiles with no LLVM and no Vulkan, on x86_64 Linux only. A run that passes writes no line to stderr. `ZTK_TEST_VERBOSE=1` prints the times, the counts, and the reason of each skip. |
| `tclsh tools/test.tcl [AREA] [TEXT]` | Runs the unit tests of the areas of the changed files, or of one area of `src/tests/areas.txt`, and prints the failed tests by name. TEXT selects tests by name. `-on REV` runs the new tests on the source of REV and prints their errors, to show that a test finds the fault. `-all` runs each test. `-why FILE` gives the area of a file, and `-list` gives the areas. Use it during the work, and `zig build test` before a land. A new test file needs a line in `src/tests/areas.txt` and an import in `src/ztk.zig` (`-check`, which `check-repo` runs). |
| `zig run tools/modmap.zig` | Prints the module map of `src/`: the imports, the importers, and the tests of each file, the cycles, and the layering breaks (`docs/dev/architecture.md`). |
| `zig build run -- file.tcl` | Runs a script. |
| `tclsh tools/oracle.tcl script.tcl args` | Runs a script in `wish` and in `ztk --headless`, and prints the difference. |
| `zig-out/bin/ztk [flags] script.tcl` | Runs a script. See `ztk --version` and the flags in `docs/dev/tasks/17-wayland.md`. |
| `tclsh tools/start.tcl N [-name WHAT-CHANGES] [-kind KIND] [-dir DIR]` | Starts the work on issue N: prints the branches `KIND/N-*` and `park/N-*` of origin, each branch `land/*`, `wip/*`, or `wrapup/*` with a commit that names `#N`, and the last 3 comments of the issue. Makes the worktree from the newest branch `KIND/N-*` or `park/N-*`, rebased on origin/main, else the new branch `KIND/N-WHAT-CHANGES` (`fix` by default) from origin/main, on the shared Zig cache. |
| `tclsh tools/land.tcl REF [-dry] [-tksuite] [-wrap CMD]` | The only way to main. Rebases a local branch, a commit, or a pushed branch `land/NAME` on origin/main, runs the build, the unit tests, `check-repo`, and the checks of the areas of the changed files, and pushes to main with a fast-forward. It comments on each issue of the commits. `-watch` lands each pushed branch `land/NAME` of origin. `-why FILE` gives the areas and the checks of a file. `-dry` with no REF runs the same checks on the current branch: run it before a push. A failed check of format or of a generated file (repo, cli-doc, bindings, buckets) gets a commit of its fix, and runs again. |
| `tclsh tools/bloat.tcl deps` | Checks the packages of `build.zig.zon`, their licenses, and the C files in git against `ci/bloat.txt` (ztk#180). `libs FILE...` checks the dynamic libraries of a program of Linux, macOS, iOS, or Android. `size VERSION FILE\|FOLDER...` checks the files of a release: the budget is the size in 1.0.0-beta.26 and 10 %. `start debug\|release FILE` checks the user instructions to the first headless frame of `ci/start.tcl`: it needs `perf` and a counter, and prints `skip` without them. A failure names the row to add or to change, and a change that raises a row gives the reason in its commit. |
| `tclsh tests/bloat.tcl` | Tests `tools/bloat.tcl`: each part passes on a right input and fails on a wrong one. It builds nothing. |

The other commands are in [docs/dev/commands.md](docs/dev/commands.md): the tests of each platform, the tools, the pictures, and the site. Search the page for a word, such as `grep -n wayland docs/dev/commands.md`, and read only its row. A new command gets its row there.

## Rules

1. Do one task at a time, in the order of the task index. Do what the task file says and stop at its "Out of scope" list.
2. Run `zig build test` before each commit. The tests must pass.
3. Add no dependency that section 6 of the plan does not list. ztk needs only the interfaces of the platform, ztcl, and the Zig standard library. The one exception is the decoders of JPEG and WebP, libjpeg-turbo and libwebp, compiled from their pinned source and linked statically (`docs/references/dependencies.md`). The build option `-Dheif`, off by default, adds libheif and libde265 for HEIC: the owner allowed them on 2026-11-29 as an opt-in. The core, the text code, the headless backend, and the direct backend link no other library.
4. Copy no code from Tk, and no code from a project with a GPL, LGPL, or AGPL license. The one exception is libheif and libde265 (LGPL-3.0), which the owner allowed on 2026-11-29 only as the opt-in `-Dheif`: link them only behind that option, and copy none of their code into ztk. zslice and Printdeck have the AGPL: do not open their source for a ztk task. Follow the manual pages of Tk and the behavior of `wish` 8.6.16. Credit each source in `docs/references/`.
5. The ztk library turns on no capability of ztcl and reaches the host only through its backend. Only the `ztk` program turns on a capability, from a flag.
6. ztk keeps its state in its own allocator. It keeps no value of the ztcl arena after a command returns.
7. Each number in a doc is measured. Give the command, the date, and the machine. A test that did not run is skipped or blocked. It is not a pass.
8. Do not change a golden file to make a test pass.
9. Start each source file with a `//!` comment that explains its algorithm, and an SPDX line for BSD-2-Clause.
10. Do not name an AI model or an AI vendor in a file or in a commit message.
11. Keep local paths and private data out of the repository.
12. Stop only your own processes, by PID. Do not open a window on the live desktop session, and do not create a display surface with the direct backend on the development machine, unless a task says so.
13. Do not change the ztcl repository. A request to ztcl goes in the report of your task.

## Token use

Use as few tokens as the work permits. These rules apply to your thoughts, to the messages between agents and sessions, and to the tool calls. They do not apply to the text that a person reads: commits, PRs, issues, docs, and the report to the user follow WRITING.md.

Thoughts and messages between agents:

- Write in short form: symbols, issue numbers, paths, and key words. Write no full sentences, no greeting, and no summary of what the reader knows.
- State a decision one time. Do not list the options that you do not use.
- A message to an agent has the goal, the scope, the rules that differ from this file, and the form of the report. Point to a file or an issue. Do not copy its text.
- An agent reports one line for each item: the issue, the commit, the state. It reports at the end, or when it cannot continue.

Tool calls:

- Put the commands that do not depend on each other in one call.
- Limit each output: `grep -n` with a pattern, `sed -n A,Bp`, `head`, `tail`, `--json` with `-q`. Do not print a full file or a full log.
- Read only the part of a file that the change needs. Do not read a file again after an edit.
- Send a long build, test, or suite to the background with its output in a log file. Read only the last lines of the log.
- Edit with one script for each change. Build and test in the same call.
- Use one worktree for each branch, so that tests of one branch run while you edit the next branch.

`ztcl code` (the module `ztcl::code`, `docs/modules/code.md` of ztcl) has tools with short output. Build the runner in the ztcl tree with `zig build`, and use its `zig-out/bin/ztcl code` in place of `grep`, `cat`, `sed`, and a direct run of a long command:

- Search and read: `ztcl code 'grep TEXT src -glob *.zig'`, `ztcl code def NAME`, `ztcl code outline FILE`, `ztcl code show FILE NAME` (the lines of one definition) or `ztcl code show FILE A-B`.
- Edit: `ztcl code replace FILE OLD NEW`, `ztcl code edit FILE {OLD NEW OLD NEW}`, `ztcl code lines FILE A B TEXT`. Each change prints one line.
- Run: `ztcl code run zig build test` gives the error lines and the tail, and keeps the full output in `.git/ztcl-code/run-N.log`. `ztcl code 'run -ask "QUESTION" {COMMAND}'` gives the answer of a cheaper model about the output.
- Put several commands in one script: `ztcl code 'def NAME` + newline + `show FILE NAME'`.

`ztcl code` has `exec`. Use it only on your own tree.

`.mcp.json` gives an agent the tools of `ztcl debug --mcp` (`docs/debugging.md` of ztcl): `ztcl_run`, `ztcl_explain`, `ztcl_records`, `ztcl_eval`, and `ztcl_disasm`. It needs `ztcl` 1.0.0-beta.2 or later on the PATH, for example from the Homebrew tap.

Work:

- Reproduce a bug with the smallest script before you read the code.
- For a difference from Tcl or Tk, generate many inputs, run them in the reference program (tclsh or wish) and in ztk, and diff the outputs. Fix until the diff is empty.
- Do not start an agent for work of a few tool calls. Start an agent for a set of issues that does not depend on your work.
- Tell the user only the result, the open decisions, and the failures.

## Generated files

A file that a tool makes is not in git. `zig build libztk` makes the C ABI of the bindings in the cache with api-gen. `zig build bindings` writes the Go, Rust, and C files of `bindings/` and `bindings/langs.json`. The docs build (`tools/site.tcl`) makes `docs/cli.md` and `bindings/langs.json`. The tag of a release has the files of the bindings (`tools/release-tag.tcl`). Do not commit these files, and do not add a check that compares a file with the output of its tool. The files that stay in git are in [docs/dev/generated.md](docs/dev/generated.md), with the reason for each.

## Commits and lands

- Follow the commit rules in WRITING.md.
- End each commit message with the line `Agent: NAME (ROLE)`, such as `Agent: Drew (architect)`, for the agent that made the change. End each issue, pull request, and comment of an agent with `— NAME, ROLE`. Never name an AI model or its maker, and add no session links. The author of a commit is the agent that made it. The owner, Jeremy Collins, is the co-author of each commit and never the author: the setup of the agent adds that line, so do not type it. No tool is a co-author.
- Do not push, add a remote, or make a tag, unless the user asks. A branch `land/NAME` and the lander are the exceptions: they are the way to main.
- Start each issue with `tclsh tools/start.tcl N -name WHAT-CHANGES`. Continue the work on origin, never redo it. A branch is named `KIND/NUMBER-WHAT-CHANGES`: the kind `fix`, `feature`, `speed`, `docs`, or `tool`, the number of the issue, and three to six words that say what changes, with no name of an agent and no counter at the end. A second try goes on in the same branch. Push unfinished work to it with a note on the issue. To land, push the same commits as `land/KIND-NUMBER-WHAT-CHANGES`. Branches with older names keep them until they land.
- Open no pull request. Work on a branch in a worktree. Sign each commit with your own key: a commit with no valid signature does not land. Never rebase a commit of another agent, as that takes the signature away.
- Name the issue in each commit: `#N` for a part of the work, `Closes #N` for the last part.
- Write the changelog entry of a change as a new file in `changes/` ([changes/README.md](changes/README.md)), not in `CHANGELOG.md`.
- Run `tclsh tools/land.tcl -dry` on the branch first: it runs the checks of the lander on the current branch, and pushes and comments nothing. Then land with `tclsh tools/land.tcl BRANCH` on a host with a build, or push the branch as `land/NAME`: the lander of the host (`tclsh tools/land.tcl -watch`) lands it. The lander rebases the branch on main, runs the checks of its areas, and pushes to main only when they pass (the top of `tools/land.tcl` has the steps and the areas). It comments on each issue with the commit and the milestone, and closes the issues of `Closes #N`. A failed land comments on the issue with the failed checks and keeps the branch.
- Use the shared Zig cache of the repo in each worktree: `~/Projects/.cache/ztk-zig` (`zig build --cache-dir ~/Projects/.cache/ztk-zig`). Do not delete it. The lander prunes it at 30 GB.
- CI does not run on a push. The release agent starts a full run of main each hour. It fixes a small failure, and writes a ticket for each other failure.
