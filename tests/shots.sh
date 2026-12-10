#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the pictures that the build makes (tools/pictures.py): two runs
# with no cache make each picture with no error and give the same bytes,
# and no stored file in docs/site/shots has the name of a made picture.
# When wish and xvfb-run are on the path, each example also runs in wish
# with no error. An example with a line `# ztk only: REASON` uses commands
# that Tk does not have, and the check skips it.
# Use: tests/shots.sh      (after: zig build)
# Exit status: 0 pass, 1 fail, 77 when ztk is not built.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
[ -x "$root/zig-out/bin/ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
cap=""
command -v systemd-run >/dev/null 2>&1 && cap="systemd-run --user --scope -q -p MemoryMax=2G -p MemorySwapMax=0 --"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
fail=0
for run in a b; do
    if ! ZTK_PICTURE_CACHE="$work/cache-$run" $cap python3 -I "$root/tools/pictures.py" "$work/$run"; then
        echo "FAIL: tools/pictures.py"
        exit 1
    fi
done
for file in "$work"/a/*.png; do
    name="$(basename "$file")"
    if ! cmp -s "$file" "$work/b/$name"; then
        echo "FAIL: $name differs between two runs"
        fail=1
    fi
    if [ -f "$root/docs/site/shots/$name" ]; then
        echo "FAIL: $name is a made picture, and docs/site/shots stores it"
        fail=1
    fi
done
[ "$fail" = 0 ] && echo "ok: $(ls "$work"/a | wc -l | tr -d ' ') pictures, equal in two runs"
if command -v wish >/dev/null 2>&1 && command -v xvfb-run >/dev/null 2>&1; then
    skipped=0
    for script in "$root"/examples/*.tcl; do
        name="$(basename "$script")"
        if grep -q '^# ztk only:' "$script"; then skipped=$((skipped + 1)); continue; fi
        out="$(cd "$root/examples" && printf 'source %s\nupdate\nputs done\nexit\n' "$name" | $cap timeout 60 xvfb-run -a wish 2>&1)"
        if [ "$out" = done ]; then echo "ok: wish runs $name"; else echo "FAIL: wish runs $name: $out"; fail=1; fi
    done
    echo "skip: $skipped examples marked ztk only"
else
    echo "SKIP: wish or xvfb-run is not on the path, so no example ran in wish"
fi
exit "$fail"
