#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks that tools/api-index.tcl gives the API index of the docs site for
# agents: valid JSON with the commands of this build. The build of the
# site writes the index (tools/site-prepare.tcl), so git has no copy that
# can go stale.
# Use: tests/api-index.sh      (after: zig build)
# Exit status: 0 pass, 1 fail, 77 when the build is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="$root/zig-out/bin/ztk"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
new="$(mktemp)"
trap 'rm -f "$new"' EXIT
timeout 60 "$ztk" --headless --exit-after-frames 1 "$root/tools/api-index.tcl" > "$new" || { echo "FAIL: tools/api-index.tcl"; exit 1; }
# On Windows python3 is often a stub of the Store that runs nothing, and
# the interpreter is python.
py=python3
$py -c 1 >/dev/null 2>&1 || py=python
$py -I -c '
import json, sys
data = json.load(open(sys.argv[1]))
text = json.dumps(data)
for name in ("button", "canvas"):
    if name not in text:
        sys.exit("FAIL: the API index has no " + name)
print("ok: tools/api-index.tcl gives the API index of this build")
' "$new"
