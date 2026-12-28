#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs the examples of the debugging pages (examples/debug/) in
# ztk --headless, with their bugs and with their fixes, and checks the
# lines that the pages show. With the argument `shots`, it also writes
# the pictures of the pages, debug-*.png, into docs/site/shots.
# Use: tests/debug-examples.sh [shots]      (after: zig build)
# Exit status: 0 pass, 1 fail, 77 when the build is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="$root/zig-out/bin/ztk"
ex="$root/examples/debug"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
fail=0
# check NAME OUTPUT LINE: OUTPUT has a line that equals LINE.
check() {
    if printf '%s\n' "$2" | grep -qxF -- "$3"; then
        echo "ok: $1"
    else
        echo "FAIL: $1: no line \"$3\" in:"
        printf '%s\n' "$2" | head -20
        fail=1
    fi
}
# no NAME OUTPUT TEXT: no line of OUTPUT has TEXT.
no() {
    if printf '%s\n' "$2" | grep -qF -- "$3"; then
        echo "FAIL: $1: a line has \"$3\""
        fail=1
    else
        echo "ok: $1"
    fi
}
run() { timeout 120 "$ztk" --headless "$@" 2>&1; }

# ---- visual-diff.tcl ----
out="$(run --scale 2 "$ex/visual-diff.tcl" "$work")"
check "visual diff: the pixels" "$out" "pixels 8990"
check "visual diff: the box" "$out" "box 64 0 170 176"
check "visual diff: the size" "$out" "size {456 352} {468 352}"
check "visual diff: the field moved" "$out" "moved .f.e2 {64 71 152 27} {70 71 152 27}"
check "visual diff: the button moved" "$out" "moved .f.save {159 139 57 27} {165 139 57 27}"
for f in before after diff; do
    [ -s "$work/$f.png" ] && echo "ok: visual diff: $f.png" || { echo "FAIL: visual diff: no $f.png"; fail=1; }
done

# ---- golden.tcl ----
out="$(run "$ex/golden.tcl")"
check "golden: the window equals the golden picture" "$out" "ok: the window equals golden-order.png"
out="$(run "$ex/golden.tcl" bug)"
check "golden: the change fails the test" "$out" "FAIL: size 228x176 -> 234x176"
check "golden: the pixels of the change" "$out" "3833 pixels changed in 64,0 170x176"

# ---- dead-button.tcl ----
out="$(run "$ex/dead-button.tcl")"
check "dead button: no count" "$out" "count 0"
check "dead button: the press goes to the banner" "$out" "event .banner <Button-1>"
check "dead button: the banner is at the click" "$out" "at 45,70: .banner Frame 0 64 91 28"
out="$(run "$ex/dead-button.tcl" fix)"
check "dead button fixed: one count" "$out" "count 1"
check "dead button fixed: the command runs" "$out" "command .add incr count"
no "dead button fixed: the banner is not at the click" "$out" ".banner Frame"

# ---- slow-resize.tcl ----
# The times depend on the machine. The check is the form of the lines.
# The curve has 6,000 steps here, for the time of a Debug build: since
# the canvas strokes are meshes, 2,000 items paint under the 100 ms of a
# slow frame.
# The stats go to stderr, and the output of the script to stdout.
out="$(ZTK_FRAME_STATS=1 timeout 120 "$ztk" --headless --exit-after-frames 1 "$ex/slow-resize.tcl" bug 6000 2>"$work/err")"
check "slow resize: 6,000 items" "$out" "items 6000"
out="$(cat "$work/err")"
if printf '%s\n' "$out" | grep -q '^ztk: slow frame [0-9]* us: events [0-9]*, style [0-9]*, layout [0-9]*, paint [0-9]*, render [0-9]*$' \
    && printf '%s\n' "$out" | grep -q '^events: count [0-9]*, p50 [0-9]* us, p99 [0-9]* us, max [0-9]* us$'; then
    echo "ok: slow resize: the lines of the frame stats"
else
    echo "FAIL: slow resize: no lines of the frame stats in:"; printf '%s\n' "$out" | head -20; fail=1
fi
# ZTK_SLOW_FRAME=0 keeps the line of a slow frame off stderr; the table
# of the stats stays.
ZTK_SLOW_FRAME=0 ZTK_FRAME_STATS=1 timeout 120 "$ztk" --headless --exit-after-frames 1 "$ex/slow-resize.tcl" bug 6000 >/dev/null 2>"$work/err"
if ! grep -q '^ztk: slow frame' "$work/err" && grep -q '^events: count' "$work/err"; then
    echo "ok: ZTK_SLOW_FRAME=0: no line of a slow frame"
else
    echo "FAIL: ZTK_SLOW_FRAME=0: stderr has:"; head -5 "$work/err"; fail=1
fi
out="$(ZTK_FRAME_STATS=1 timeout 120 "$ztk" --headless --exit-after-frames 1 "$ex/slow-resize.tcl" fix 6000 2>/dev/null)"
check "slow resize fixed: one item" "$out" "items 1"

# ---- mcp-diff.jsonl: the visual diff from an agent ----
out="$(cd "$ex" && timeout 60 "$ztk" --mcp order.tcl <mcp-diff.jsonl 2>/dev/null)"
check "mcp: the mark" "$out" '{"jsonrpc":"2.0","id":2,"result":{"content":[{"type":"text","text":"Marked before."}],"isError":false}}'
if printf '%s\n' "$out" | grep '"id":4,' | grep -qF 'moved .f.e2 64,71 152x27 -> 70,71 152x27'; then
    echo "ok: mcp: the diff names the moved field"
else
    echo "FAIL: mcp: the diff:"; printf '%s\n' "$out" | tail -3 | cut -c1-400; fail=1
fi

if printf '%s\n' "$out" | grep '"id":4,' | grep -qF '\n2371 pixels changed in 64,0 170x176\n'; then
    echo "ok: mcp: the pixels of the change"
else
    echo "FAIL: mcp: the pixels of the change:"; printf '%s\n' "$out" | tail -3 | cut -c1-400; fail=1
fi

# ---- the pictures ----
if [ "${1:-}" = shots ]; then
    shots="$root/docs/site/shots"
    cp "$work/before.png" "$shots/debug-diff-before.png"
    cp "$work/after.png" "$shots/debug-diff-after.png"
    cp "$work/diff.png" "$shots/debug-diff-changed.png"
    # The command exit writes no screenshot, so the shot script replaces it.
    printf 'proc exit {args} {}\nsource {%s}\n' "$ex/dead-button.tcl" >"$work/shot.tcl"
    ZTK_NO_ANIMATION=1 timeout 60 "$ztk" --headless --scale 2 --exit-after-frames 1 \
        --screenshot "$shots/debug-dead-button.png" "$work/shot.tcl" >/dev/null 2>&1
    for f in debug-diff-before debug-diff-after debug-diff-changed debug-dead-button; do
        [ -s "$shots/$f.png" ] && echo "wrote $shots/$f.png" || { echo "FAIL: no picture $f.png"; fail=1; }
    done
fi
exit $fail
