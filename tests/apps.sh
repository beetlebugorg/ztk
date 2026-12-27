#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Drives the two canvas apps on the headless backend. The spreadsheet
# runs examples/spreadsheet.tcl with tests/scripts/spreadsheet-test.tcl
# after it, and each check prints "ok" or "FAIL". The vector tool is a
# project: `ztk test` runs its tests/ with file and channels, which
# tests/files.test asks for, and the SVG of its page must parse as XML,
# with the page, the shapes, and the text.
# Use: tests/apps.sh [shots]     (after: zig build)
# With `shots`, it also writes the pictures of examples/vector/README.md
# into docs/site/shots: example-vector-SCHEME.png, the window at 920 by
# 600, and example-vector-phone-SCHEME.png, a phone at 390 by 844 with
# the look of a touch screen.
# Exit status: 0 pass, 1 fail, 77 when ztk is not built.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="$root/zig-out/bin/ztk"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
cap="systemd-run --user --scope -q -p MemoryMax=2G -p MemorySwapMax=0 --"
# Only Linux with a user session of systemd has systemd-run. Elsewhere,
# and in a container, the apps run with no memory cap (ztk#681).
if ! $cap true >/dev/null 2>&1; then
    echo "note: systemd-run --user does not run here, so the apps run with no memory cap"
    cap=
fi
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
fail=0
# The program has no `source` by default (D19), so the test is one file.
cp "$root/examples/spreadsheet.css" "$work/"
cat "$root/examples/spreadsheet.tcl" "$root/tests/scripts/spreadsheet-test.tcl" > "$work/spreadsheet.tcl"
(cd "$work" && $cap timeout 120 "$ztk" --headless spreadsheet.tcl > "$work/spreadsheet.out" 2>&1)
code=$?
grep -v '^frames: ' "$work/spreadsheet.out"
if [ "$code" -ne 0 ] || ! grep -q '^fails: 0$' "$work/spreadsheet.out"; then
    echo "FAIL: the test of examples/spreadsheet.tcl (status $code)"
    fail=1
fi
if (cd "$root/examples/vector" && $cap timeout 300 "$ztk" test --allow file,channels > "$work/vector.out" 2>&1); then
    echo "ok: the tests of examples/vector"
else
    cat "$work/vector.out"
    echo "FAIL: the tests of examples/vector"
    fail=1
fi
# ztk::style load reads only the folder of the main script, so the
# script of the SVG runs in a copy of the project.
cp -R "$root/examples/vector" "$work/vector"
cat > "$work/vector/svg.tcl" <<'EOF'
source [file join [file dirname [info script]] main.tcl]
update
# The sample has no text, so the export of a text gets a shape of its own.
vector::doc::add $::vector::c text {320 200} [vector::panel::style] Hello
update
puts -nonewline [vector::files::render svg]
exit
EOF
(cd "$work/vector" && $cap timeout 120 "$ztk" --headless svg.tcl > "$work/drawing.svg" 2> "$work/svg.err") || { cat "$work/svg.err"; fail=1; }
if [ "${1:-}" = shots ]; then
    for scheme in light dark; do
        dark=""; [ "$scheme" = dark ] && dark=--dark
        (cd "$root/examples/vector" && $cap timeout 120 "$ztk" --headless $dark --scale 2 --size 960x680 --exit-after-frames 3 \
            --screenshot "$root/docs/site/shots/example-vector-$scheme.png" main.tcl > /dev/null 2>&1) || fail=1
        (cd "$root/examples/vector" && $cap timeout 120 "$ztk" --headless $dark --touch --scale 3 --size 390x844 --exit-after-frames 3 \
            --screenshot "$root/docs/site/shots/example-vector-phone-$scheme.png" main.tcl > /dev/null 2>&1) || fail=1
    done
    echo "shots: docs/site/shots/example-vector-*.png"
fi
python3 -I - "$work/drawing.svg" <<'PY' || fail=1
import sys, xml.etree.ElementTree as ET
ns = "{http://www.w3.org/2000/svg}"
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception as e:
    print(f"FAIL: the SVG export does not parse: {e}"); sys.exit(1)
tags = [e.tag.replace(ns, "") for e in root.iter()]
ok = root.tag == ns + "svg" and root.get("viewBox") == "0 0 640 400" and tags.count("path") >= 8 and "text" in tags
print(("ok" if ok else "FAIL") + f": the SVG of examples/vector parses as XML, {len(tags)} elements")
sys.exit(0 if ok else 1)
PY
exit "$fail"
