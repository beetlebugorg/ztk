#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs `CANVAS svg import` in `ztk --headless --root DIR` on an SVG
# document with images of files: a file in the root becomes an image
# item, and a path out of the root (../x.png, /x.png) is refused with
# the error of `image create photo -file`. No window opens.
# Use: tests/svg-import-root.sh [ztk]      (after: zig build)
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/box"
cat > "$tmp/box/run.tcl" <<'TCL'
image create photo p -width 2 -height 2
p put red -to 0 0 2 2
p write in.png -format png
file copy in.png ../out.png
TCL
cd "$tmp/box" && "$ztk" --headless "$tmp/box/run.tcl" >/dev/null 2>&1
[ -f "$tmp/box/in.png" ] && [ -f "$tmp/out.png" ] || { echo "FAIL: setup"; exit 1; }
cat > "$tmp/box/check.tcl" <<'TCL'
canvas .c
foreach href {in.png ../out.png /out.png} {
    set code [catch {.c svg import "<svg width='4' height='4'><image href='$href' width='2' height='2'/></svg>"} r]
    puts "$href $code $r"
}
exit
TCL
out="$(cd "$tmp/box" && "$ztk" --headless --root "$tmp/box" "$tmp/box/check.tcl" 2>&1)"
fail=0
check() {
    case "$out" in
    *"$2"*) echo "ok: $1" ;;
    *) echo "FAIL: $1 (want '$2' in:"; echo "$out"; echo ")"; fail=1 ;;
    esac
}
check "a file in the root" "in.png 0 1"
check "a path up out of the root" "../out.png 1 couldn't open \"../out.png\""
check "a path from / out of the root" "/out.png 1 couldn't open \"/out.png\""
exit $fail
