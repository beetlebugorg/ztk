#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Writes docs/cli.md, the page of the ztk program, from the help texts
# that the program prints. The page and the program then give the same
# flags.
# Use: tools/cli-doc.sh [ztk] > docs/cli.md   (after: zig build)
# CI compares the output with docs/cli.md.
set -eu
ztk=${1:-zig-out/bin/ztk}
cat <<'T'
# The ztk program

This page has each form of the command line of `ztk`: the flags of a run, and `ztk bundle`. It comes from the help texts of the program (`ztk --help` and `ztk bundle --help`), through `tools/cli-doc.sh`.

`ztk script.tcl` runs a Tk script in a window. The flags of the interpreter, such as `--allow`, `--root`, and `--tcl`, are those of ztcl: see [the ztcl program](https://beetlebug.org/ztcl/cli/).

## A run and its flags

```text
T
"$ztk" --help
cat <<'T'
```

## ztk bundle

`ztk bundle` makes an app for Linux, macOS, Windows, or Android from a script and its files. An Android app needs a native library (`--runner`) until ztk has an Android runtime (ztk#305).

```text
T
"$ztk" bundle --help
echo '```'
