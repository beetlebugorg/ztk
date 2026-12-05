#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""Selects the jobs of ci.yml from the changed files of a pull request or a push.

Usage:
  tools/ci-paths.py select [--full] [--pr] [--github FILE] < files
  tools/ci-paths.py graph
  tools/ci-paths.py reach ROOT.zig

Each job of the table JOBS lists its Zig roots and its globs. The paths of
a job are the globs and each file that a root reaches through @import and
@embedFile. The tool reads these lines from the source: it needs no build.
A named import (@import("ztcl")) resolves through the table NAMED.

The rules, in this order:
1. A deep file selects each job: a file of DEEP, or a Zig file that more
   than DEEP_SHARE of the roots reach (the core of the interpreter).
2. A file in the paths of a job selects that job.
3. A file outside each job and outside QUIET selects each job, so that
   a missing path makes CI run more, never less.

The output has one line for each job: "run" with the file that selected
it, or "skip". With --github, the tool also writes NAME=true or
NAME=false for each job to FILE, in the format of $GITHUB_OUTPUT.
With --full, each job runs (the schedule and a full run by hand).
With --pr, only the quick gates of a pull request can run. Without
--pr, a gate with "pr_only" skips.
"""

import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# The named modules of build.zig. The module ztcl comes from the package
# of build.zig.zon, so a new version of it is a change of a deep file.
NAMED = {
    "ztk": "src/ztk.zig",
    "raster": "src/render/raster/raster.zig",
}

# The files that select each job.
DEEP = [
    "build.zig",
    "build.zig.zon",
    ".github/workflows/**",
    ".github/actions/**",
    "tools/ci-paths.py",
]
# A Zig file that more than this share of the roots reach is deep.
DEEP_SHARE = 0.6

# Files that select no job: text for people, and files of other workflows.
QUIET = [
    "LICENSE",
    "licenses/**",
    ".github/ISSUE_TEMPLATE/**",
    ".github/DISCUSSION_TEMPLATE/**",
    "docs/dev/**",
    "ci/**",
    "bench/**",
    "skills/**",
    "tools/release-*",
    "tools/modmap.*",
    ".gitignore",
    ".gitattributes",
    "AGENTS.md",
    "PROCESS.md",
    "WRITING.md",
    "DISCUSSIONS.md",
]

# The site and the pages of the commands.
DOCS = [
    "docs/**",
    "*.md",
    "changes/**",
    "tools/changelog.py",
    "examples/**",
    "assets/**",
    "tools/build-docs.py",
    "tools/site-a11y.mjs",
    "tools/check-commands.py",
    "tools/doc-style.py",
    "tools/docs-requirements.txt",
    "tools/pictures.py",
    "tools/game-shots.tcl",
    "tools/ref*",
    "tools/shots.sh",
    "tests/top/fixture.jsonl",
]
WEB = [
    "web/**",
    "npm/**",
    "tests/web*",
    "tests/browser*.mjs",
    "tools/web*",
    "tools/wasm*",
]

MAIN = "src/main.zig"

# The gates of ci.yml: each gate has its jobs, its Zig roots, and its globs.
# "pr" marks the quick gates that a pull request runs. A pull request
# skips the other gates: they run on a push to main and on the schedule.
# "pr_only" marks a gate that a push to main skips, because a bigger job
# of main tests the same.
JOBS = {
    "quick": {
        "jobs": "Quick check (build, unit tests)",
        "pr": True,
        "pr_only": True,
        "roots": [MAIN, "src/ztk.zig"],
        "globs": ["src/**", "tests/**", "tools/*.zig"],
    },
    "docs": {
        "jobs": "Docs build",
        "pr": True,
        "roots": [MAIN],
        "globs": DOCS,
    },
    "test": {
        "jobs": "Test (Linux)",
        "roots": [MAIN, "src/ztk.zig"],
        "globs": ["src/**", "tests/**", "tools/*.sh", "tools/*.py", "tools/*.tcl", "examples/**", "assets/**", "docs/cli.md"],
    },
    "test_arm": {
        "jobs": "Test (Linux AArch64)",
        "roots": [MAIN],
        "globs": ["src/platform/**", "src/render/**", "tests/elf/**", "tests/elf*.sh"],
    },
    "pixel_macos": {
        "jobs": "Pixels (macOS look)",
        "roots": [MAIN],
        "globs": ["src/style/**", "src/render/**", "tools/native-ref/**", "tests/golden/**"],
    },
    "ios": {
        "jobs": "Test (iOS Simulator)",
        "roots": ["src/libztk.zig", "src/libztk_tk.zig"],
        "globs": ["src/platform/**", "tests/ios/**", "tests/ios-*", "packaging/**"],
    },
    "cross": {
        "jobs": "Bundle (each target)",
        "roots": [MAIN, "src/libztk.zig", "src/android_main.zig"],
        "globs": ["src/**", "packaging/**", "tests/bundle-*", "tools/runtimes-*", "tools/runtime-sign.zig", "tools/pe-imports.py"],
    },
    "wasm": {
        "jobs": "WebAssembly",
        "roots": ["src/web.zig"],
        "globs": WEB + ["tools/wasm-tk-gen.py"],
    },
}

IMPORT_RE = re.compile(r'@(?:import|embedFile)\("([^"]+)"\)')


def glob_re(pattern):
    out = ""
    i = 0
    while i < len(pattern):
        c = pattern[i]
        if pattern.startswith("**/", i):
            out += "(?:.*/)?"
            i += 3
            continue
        if pattern.startswith("**", i):
            out += ".*"
            i += 2
            continue
        out += "[^/]*" if c == "*" else "[^/]" if c == "?" else re.escape(c)
        i += 1
    return re.compile(out + "$")


def matcher(patterns):
    regs = [glob_re(p) for p in patterns]
    return lambda f: any(r.match(f) for r in regs)


_deps = {}


def deps(path):
    """The files that one file names in @import and @embedFile."""
    if path in _deps:
        return _deps[path]
    out = []
    try:
        with open(os.path.join(ROOT, path), encoding="utf-8", errors="replace") as fh:
            text = fh.read()
    except OSError:
        _deps[path] = out
        return out
    base = os.path.dirname(path)
    for name in IMPORT_RE.findall(text):
        if name in NAMED:
            out.append(NAMED[name])
        elif "/" in name or "." in name:
            p = os.path.normpath(os.path.join(base, name))
            if os.path.isfile(os.path.join(ROOT, p)):
                out.append(p)
    _deps[path] = out
    return out


_reach = {}


def reach(root):
    if root in _reach:
        return _reach[root]
    seen = set()
    todo = [root]
    while todo:
        f = todo.pop()
        if f in seen:
            continue
        seen.add(f)
        if f.endswith(".zig"):
            todo.extend(deps(f))
    _reach[root] = seen
    return seen


def all_roots():
    roots = []
    for job in JOBS.values():
        for r in job["roots"]:
            if r not in roots:
                roots.append(r)
    return roots


def deep_files():
    roots = all_roots()
    count = {}
    for r in roots:
        for f in reach(r):
            count[f] = count.get(f, 0) + 1
    return {f for f, n in count.items() if n > DEEP_SHARE * len(roots)}


def select(files, full):
    if full:
        return {name: "full run" for name in JOBS}
    deep = deep_files()
    is_deep = matcher(DEEP)
    is_quiet = matcher(QUIET)
    paths = {}
    for name, job in JOBS.items():
        files_of = set()
        for r in job["roots"]:
            files_of |= reach(r)
        paths[name] = (files_of, matcher(job["globs"]))
    why = {}
    for f in files:
        if is_deep(f) or f in deep:
            for name in JOBS:
                why.setdefault(name, f + " (deep)")
            continue
        hit = False
        for name, (files_of, glob) in paths.items():
            if f in files_of or glob(f):
                why.setdefault(name, f)
                hit = True
        if not hit and not is_quiet(f):
            for name in JOBS:
                why.setdefault(name, f + " (in no map)")
    return why


def main(argv):
    if len(argv) >= 2 and argv[1] == "graph":
        roots = all_roots()
        for r in roots:
            print(f"{len(reach(r)):5d} {r}")
        deep = sorted(deep_files())
        print(f"deep: {len(deep)} files reached by more than {DEEP_SHARE:.0%} of {len(roots)} roots")
        for f in deep:
            print("  " + f)
        return 0
    if len(argv) == 3 and argv[1] == "reach":
        for f in sorted(reach(argv[2])):
            print(f)
        return 0
    if len(argv) < 2 or argv[1] != "select":
        print(__doc__.strip(), file=sys.stderr)
        return 2
    full = "--full" in argv
    pr = "--pr" in argv
    out = None
    if "--github" in argv:
        out = argv[argv.index("--github") + 1]
    files = [] if full else [l.strip() for l in sys.stdin if l.strip()]
    why = select(files, full)
    lines = []
    for name, job in JOBS.items():
        run = name in why
        if not run:
            state = "skip  (no change in its paths)"
        elif pr and not job.get("pr"):
            run = False
            state = f"skip  (main and the schedule only; {why[name]})"
        elif not pr and not full and job.get("pr_only"):
            run = False
            state = "skip  (pull requests only)"
        else:
            state = f"run   {why[name]}"
        print(f"{name:13s} {state}   [{job['jobs']}]")
        lines.append(f"{name}={'true' if run else 'false'}")
    if out:
        with open(out, "a", encoding="utf-8") as fh:
            fh.write("\n".join(lines) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
