# ztk#2568: the lander keeps a green full run when main moves by text

The lander throws away a green full run when main moves during the checks,
even when main moved only in files that select no check. This brings the two
halves of tile57#135 to ztk's merge-based lander, with a false-origin test
first. ztk already has half 2 (the fast and full split through `land::fast`);
it needs half 1.

## The trap

`land::attemptRuns`, after a green run, fetches main. When `origin/main` is no
longer the base it sets `result moved`, records `rememberPass`, and loops to
run every check again. The green of the pass in hand is lost. `passedBase`
only lets a *later* pass take the fast path.

## Half 1: salvage a green full run after a text move

When main moved only in files that select text checks (nothing the run's long
checks read), the long checks still hold for the code. Re-merge the items on
the new main, re-check the text on that very tree, and push the green, in
place of running the whole suite again.

ztk maps to tile57 like this:

| tile57 | ztk |
|---|---|
| `textChecks {fmt repo changes pictures check-pages}` | a new `textChecks`: the checks that run no compiler and no long suite (candidates: `repo cli-doc refcheck api-index package-paths theme-contrast buckets`). `build`, `unit`, `web`, `site`, `tksuite`, `bindings`, `speed` are not text checks. |
| "a moved file selects a non-text check" | `plan $files 0` holds a check not in `textChecks`. A moved file in `quietPaths` (not `loud`) selects nothing, so a quiet-only move is always a text move. |
| `prepare {wt items {clean 1} {onto ""}}` | extend `land::prepare` to take an optional `onto` base (default `origin/main`) and an optional clean flag. Keep the merge, the signatures, and the empty-merge guard. |
| `land::moved items base tree` | same shape: merge items on `base` in a scratch worktree and confirm the tree equals `tree`; merge on current main and diff; return the moved files, or `code` when a merge fails, nothing moved, or a moved file selects a non-text check. git only, no branch code. |
| `land::textMove dir items base tree rows onmain secs tries` (publish job) | same: if `moved` is not `code`, leave a request in `DIR/recheck`; one request per stack; never reset a waiting one. |
| `land::recheck dir o` (check job, no rights) | same: for each request, look again at what moved; re-run the text checks of the full run and of the moved files on the new tree; keep the other rows; hand a passed full result to the publish. A red or infra re-check only begins again, bounded by `tries`. |
| publish re-verifies tree + signatures | ztk `land::publish` already fetches tips, remakes the merge, and checks the tree; it calls `textMove` when it finds main moved, and serves `recheck` requests. |

Safety never rests on half 1: the publish still remakes the merge, checks the
tree equals the checked one, and checks the signatures, on the very tree it
pushes.

## The stack of two branches with the same tip

Two branches in one stack can point at the same commit (seen 2026-12-23
08:34). `moved`/`recheck` key a request by the lead branch and carry the whole
stack as `{branch commit}` pairs, so the same tip under two names is one
request and lands once. The test covers it.

## The false-origin test, first

Port tile57's `tools/test/land-workflow.tcl` to ztk as `tools/test/land-
workflow.tcl`. It needs test-only hooks in the lander, with no change to
production behavior:

- `ZTK_LAND_FAKE=SECONDS`: each check sleeps that long in place of running.
- `ZTK_LAND_FAKE_FAIL=NAME or NAME=KIND`: the check fails, with a kind
  (`fail`, `infra`, ...).
- a local-GitHub path: when `ZTK_LAND_FAKE` is set and `origin` is a local
  directory, `land::merged` makes the merge with local git in place of
  `gh api repos/{owner}/{repo}/merges`, and `unsigned` trusts the commits.

The harness makes a bare repo as `origin`, a clone, and branches `land/NAME`,
and drives `land -watch -once -handoff` and `land -publish` through the fast,
full, fail, conflict, stack, and moved paths, then the half-1 paths: a quiet
move salvages, a code move does not, a second move during the re-check begins
again, and the same tip in a stack lands once.

## Rules

Nothing rebases the commits of others: ztk merges, and GitHub signs the merge.
A red or infra re-check never fails a branch. Every re-check costs one try, so
a run of moves cannot loop for ever. The land of main is the only way to main.
