#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs tests/file-dialog.tcl: the file dialog that ztk draws, headless,
# in a temp folder.
# Use: tests/file-dialog.sh [ztk]      (after: zig build)
# Exit status: 0 pass, 1 fail, 77 when the build is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
timeout 60 "$ztk" --headless --allow file "$root/tests/file-dialog.tcl" "$dir/files"
