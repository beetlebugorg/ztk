#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""Gives each test of the Tk suite that does not pass on ztk a bucket.

Use: python3 -I tools/tksuite-bucket.py [-o open.tsv] [tests.tsv]
     python3 -I tools/tksuite-bucket.py --wish LOGS > tools/tksuite-wish-tests.tsv
     python3 -I tools/tksuite-bucket.py --self-test

tests.tsv is the output of `tools/tksuite.sh -p`, docs/dev/tksuite-tests.tsv
by default. The rules are in tools/tksuite-buckets.tsv, and the results of
real wish 8.6.16 for each test are in tools/tksuite-wish-tests.tsv.

The bucket of a test that fails, is skipped, or is blocked is the bucket
of the first rule that matches it. A rule has a kind (fail, skip,
blocked, or *), a glob for `file/name`, and a regular expression for the
detail: the constraint of a skip, the start of the result of a failure,
or the reason of a blocked file. With no rule, a skip of a test that
wish skips too, or a failure of a test that wish fails too, is `tcl`; a
skip is `feature`, and a failure or a blocked test is `bug`.

--wish reads the logs of `tools/tk-run.sh SRC WORK LOGS`, the output of
tcltest with `-verbose pse` for each file, and prints the result of each
test in wish: file, kind, name, and the constraint of a skip.

It prints the count of each bucket, and with -o writes one line for each
test that does not pass: file, kind, name, bucket, reason.
"""

import fnmatch
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BUCKETS = ("bug", "feature", "message", "platform", "internals", "fonts", "tcl")


def rows(path):
    """The lines of a TSV file with no comment, as lists of cells."""
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.rstrip("\n")
            if line and not line.startswith("#"):
                yield line.split("\t")


def load_rules(path):
    rules = []
    for cells in rows(path):
        if len(cells) != 5:
            raise ValueError(f"{path}: a rule has 5 cells: {cells}")
        kind, glob, detail, bucket, reason = cells
        if bucket not in BUCKETS:
            raise ValueError(f"{path}: no bucket {bucket!r}")
        rules.append((kind, glob, re.compile(detail), bucket, reason))
    return rules


def load_wish(path):
    """The kind of each test in wish: {(file, name): kind}."""
    return {(c[0], c[2]): c[1] for c in rows(path)}


def bucket_of(rules, wish, file, kind, name, detail):
    for rkind, glob, rx, bucket, reason in rules:
        if rkind not in ("*", kind):
            continue
        if not fnmatch.fnmatchcase(f"{file}/{name}", glob):
            continue
        if rx.search(detail):
            return bucket, reason
    w = wish.get((file, name))
    if kind == "skip" and w == "skip":
        return "tcl", "real wish skips it too"
    if kind == "fail" and w == "fail":
        return "tcl", "real wish fails it too"
    if kind == "skip":
        return "feature", "a constraint that is false in ztk and true in wish"
    return "bug", "a difference from wish with no rule"


def classify(rules, wish, tests):
    """The open tests: (file, kind, name, count, bucket, reason)."""
    out = []
    for cells in tests:
        file, kind, name, detail = (cells + [""] * 4)[:4]
        if kind == "pass":
            continue
        count = 1
        if kind == "blocked":
            count = int(detail.split(":", 1)[0])
            detail = detail.split(":", 1)[1].strip() if ":" in detail else ""
        bucket, reason = bucket_of(rules, wish, file, kind, name, detail)
        out.append((file, kind, name, count, bucket, reason))
    return out


LOG_LINE = re.compile(r"^(?:\+\+\+\+ (\S+) (PASSED|SKIPPED)(?:: ?(.*))?|==== (\S+) .*FAILED)$")


def wish_tests(logs):
    """The result of each test in the logs of tk-run.sh: (file, kind, name, detail)."""
    out = []
    for log in sorted(os.listdir(logs)):
        if not log.endswith(".test.log"):
            continue
        file = log[: -len(".log")]
        if file.startswith("ttk_"):
            file = "ttk/" + file[4:]
        with open(os.path.join(logs, log), encoding="utf-8", errors="replace") as f:
            for line in f:
                m = LOG_LINE.match(line.rstrip("\n"))
                if not m:
                    continue
                if m.group(4):
                    # tcltest prints the line of a failure before and
                    # after its report.
                    if (file, "fail", m.group(4), "") not in out[-1:]:
                        out.append((file, "fail", m.group(4), ""))
                elif m.group(2) == "PASSED":
                    out.append((file, "pass", m.group(1), ""))
                else:
                    out.append((file, "skip", m.group(1), (m.group(3) or "").strip()))
    return out


def self_test():
    rules = [
        ("skip", "*", re.compile("^win$"), "platform", "Windows"),
        ("fail", "a.test/a-2.*", re.compile("^code 1/1"), "message", "m"),
        ("blocked", "b.test/*", re.compile("pipelines"), "feature", "f"),
    ]
    wish = {("a.test", "a-3"): "skip", ("a.test", "a-4"): "fail"}
    tests = [
        ["a.test", "pass", "a-0", ""],
        ["a.test", "skip", "a-1", "win"],
        ["a.test", "fail", "a-2.1", "code 1/1: x | want: y"],
        ["a.test", "skip", "a-3", "other"],
        ["a.test", "fail", "a-4", "code 0/0,2: 1 | want: 2"],
        ["a.test", "fail", "a-5", "code 0/0,2: 1 | want: 2"],
        ["a.test", "skip", "a-6", "other"],
        ["b.test", "blocked", "*", "3: command pipelines are not available"],
    ]
    got = [(r[2], r[3], r[4]) for r in classify(rules, wish, tests)]
    want = [
        ("a-1", 1, "platform"), ("a-2.1", 1, "message"), ("a-3", 1, "tcl"),
        ("a-4", 1, "tcl"), ("a-5", 1, "bug"), ("a-6", 1, "feature"), ("*", 3, "feature"),
    ]
    assert got == want, got
    lines = ["++++ a-1 PASSED", "++++ a-2 SKIPPED: win", "==== a-3 the desc FAILED", "==== Contents of test case:"]
    assert [LOG_LINE.match(l) is not None for l in lines] == [True, True, True, False]
    print("ok: tksuite-bucket self test")


def main():
    args = sys.argv[1:]
    if args == ["--self-test"]:
        self_test()
        return 0
    if args[:1] == ["--wish"] and len(args) == 2:
        print("# The result of each test of Tk 8.6.16 in real wish 8.6.16: file, kind,")
        print("# name, and the constraint of a skip. Made by")
        print("# `python3 -I tools/tksuite-bucket.py --wish LOGS` from the logs of")
        print("# `xvfb-run -a tools/tk-run.sh .tk-src/core-8-6-16 WORK LOGS`, on the")
        print("# wish of tools/tksuite-wish.tsv.")
        for r in wish_tests(args[1]):
            print("\t".join(r))
        return 0
    out_path = None
    if args[:1] == ["-o"]:
        if len(args) < 2:
            print("use: tksuite-bucket.py [-o open.tsv] [tests.tsv] | --self-test", file=sys.stderr)
            return 2
        out_path = args[1]
        args = args[2:]
    tests_path = args[0] if args else os.path.join(ROOT, "docs/dev/tksuite-tests.tsv")
    rules = load_rules(os.path.join(ROOT, "tools/tksuite-buckets.tsv"))
    wish = load_wish(os.path.join(ROOT, "tools/tksuite-wish-tests.tsv"))
    out = classify(rules, wish, rows(tests_path))
    totals = {b: 0 for b in BUCKETS}
    for r in out:
        totals[r[4]] += r[3]
    for b in BUCKETS:
        print(f"{b}\t{totals[b]}")
    print(f"total\t{sum(totals.values())}")
    if out_path:
        with open(out_path, "w", encoding="utf-8") as f:
            f.write("# The bucket of each test of Tk 8.6.16 that does not pass on ztk:\n")
            f.write("# file, kind, name, count, bucket, reason. Made by\n")
            f.write("# `python3 -I tools/tksuite-bucket.py -o` from docs/dev/tksuite-tests.tsv.\n")
            for r in out:
                f.write("\t".join(str(c) for c in r) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
