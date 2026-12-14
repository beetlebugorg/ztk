#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the widget reference with the ztk program: the shape of each
# entry, the self test of tools/refdoc.tcl, the examples and the errors
# in each Tcl release, and the coverage of the registered widgets. CI
# runs it in the job Test (Linux), and the local gate runs it too
# (PROCESS.md: a check of CI is also in the gate).
#
#   tools/ref-check.sh [ztk]      (after: zig build)
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="$root/zig-out/bin/ztk"
# On Windows the program is ztk.exe, and exec of Tcl needs that name.
[ -f "$ztk.exe" ] && ztk="$ztk.exe"
ztk="${1:-$ztk}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$root"
"$ztk" --headless --allow interp,exec tools/refdoc.tcl lint
"$ztk" --headless --allow interp,exec tools/refdoc.tcl selftest
"$ztk" --headless --allow interp,exec,env tools/refdoc.tcl check "$ztk"
"$ztk" --headless --allow interp,exec tools/refdoc.tcl widgets "$work/widgets.txt"
"$ztk" --headless --allow file,channels,webview tools/ref-coverage.tcl "$work/widgets.txt"
# Each BSD-2-Clause header has its copyright line (tools/copyright.tcl).
"$ztk" --headless --allow exec tools/copyright.tcl
