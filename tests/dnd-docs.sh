#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs the examples of docs/drag-and-drop.md in ztk --headless with the
# checks of tests/dnd-docs.tcl: drops, the highlight of a target, drags
# between widgets of one app, and the order of a list.
# Use: tests/dnd-docs.sh [ztk program]
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
python3 -I - "$root/docs/drag-and-drop.md" "$work" <<'PY'
import pathlib, re, sys
blocks = re.findall(r"```tcl\n(.*?)```", pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"), re.S)
for i, b in enumerate(blocks):
    (pathlib.Path(sys.argv[2]) / f"s{i}.tcl").write_text(b, encoding="utf-8")
PY
"$ztk" --headless "$root/tests/dnd-docs.tcl" "$work"
