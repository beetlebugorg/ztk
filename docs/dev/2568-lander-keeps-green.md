# The lander moves main forward, and makes no commit (ztk#2568)

Jeremy asked that the lander stop writing commits on main. GitHub signed a
`Merge NAME:` commit for each land, authored by github-actions, and the
history filled with them. From now on main gets only the commits of the
people who did the work, with their own signature.

## The rule

The lander makes no commit. It moves main forward to the tip of the branch
(a fast-forward), and only when:

1. the tip has the main of now below it (the author rebased onto the newest
   main before the push),
2. each commit is signed, and
3. the checks are green.

When the tip does not have the main of now below it, the lander refuses with
a sentence for the author: bring the branch onto the newest main, sign your
commits, and push `land/` again. It writes no commit, and main does not
change.

The author brings their own commits onto the newest main before they push
`land/`. That is a rebase of their own commits. The lander never rebases the
commits of another person, because that drops the signature. A branch with
the work of two people rebases onto main as a merge that one of them signs,
and the lander moves main forward to it.

## This step

The first step, green now in `tools/test/land-workflow.tcl`:

- A branch on the newest main fast-forwards. Main becomes the tip exactly,
  with the author's subject, author, and signature. No merge commit.
- A branch on an older base can not fast-forward, so the lander asks for a
  rebase at once, before the first check, not after a 40 minute run. A
  branch that conflicts with main is on an older base too, so the same
  answer comes, and the rebase surfaces the conflict for the author.
- A branch that merges main into itself gets the same answer: rebase your
  own commits in place of a merge of main. A merge of two of our own
  branches stays allowed.
- Main that moves during the checks asks for the same rebase, with no retry
  and no merge: a moved main is not a fast-forward.
- `land.yml` runs one at a time, its four jobs in a row (check-fast,
  publish-fast, check-full, publish-full). So the fast lane pushes before
  the full check of the same run begins, and the full check takes the main
  the fast push left, which it lands by a fast-forward. A hand land from a
  host asks `land::fullInFlight` (fail closed) to wait, up to 40 minutes,
  while a full check of CI runs; in CI the order of the jobs gives this.
- `check-full` runs the parts of a full run in jobs at the same time
  (`-part NAME`, the table `parts` of `tools/land.tcl`). Each part writes
  `NAME.PART.land`, and `land::results` puts them together: the branch lands
  only when each part passed for the same tip, main, and tree, and when the
  parts have a result for each check of the branch. A check that no part
  names is in the part `main`. Each part builds in a new empty Zig cache,
  because `zig build test` runs no test when a kept cache has its result.
- A branch that only needs the newest main has not failed: the lander puts
  one comment on the tip commit, and writes nothing on the issue.
- Two branches pushed together land one at a time. The lander moves main to
  the first tip and asks the author to bring the second onto the new main.
  There is no stack and no merge.
- A deep file (`build.zig`, a workflow, the lander) takes the full checks
  even on a branch that is on main, so a one-line change there does not land
  after a compile check alone.

`land::forward` holds the fast-forward and the refusal. `land::merged`, which
let GitHub make and sign a merge, is gone.

## Next

- The green-tree memory (the work of tile57#135): when main moves during the
  checks, the lander tests the merge in a folder and remembers the green
  tree. When the author rebases and pushes a tip whose tree matches that
  one, main moves forward at once, with no second run.
- A stack of branches: the first goes in, and the lander asks for each of
  the rest in the hub.
