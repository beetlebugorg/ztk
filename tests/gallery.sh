#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs examples/platform-gallery.tcl in ztk --headless in each state of
# its pictures, and checks the tab, the focus, and the columns of each
# state. Then it scrolls examples/gallery.tcl in a low window.
# The state comes from the arguments, from ZTK_GALLERY, and from the file
# gallery.state next to the script, so each way runs once.
# Use: tests/gallery.sh [ztk]      (after: zig build)
# Exit status: 0 pass, 1 fail, 77 when the build is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
# The last check runs in another folder.
case "$ztk" in /*) ;; *) ztk="$PWD/$ztk" ;; esac
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cp "$root/examples/platform-gallery.tcl" "$work/"
cat >"$work/check.tcl" <<'TCL'
source [file join [file dirname [info script]] platform-gallery.tcl]
after 200 {
    puts "tab=[winfo name [.main.b.tabs select]] focus=[expr {[focus] eq "" ? "none" : [winfo name [focus]]}] columns=[expr {[dict get [grid info .main.b] -row] == 1 ? 2 : 1}]"
    exit
}
TCL
fail=0
check() {
    want="$1"
    shift
    got="$(timeout 60 "$@" 2>"$work/err" | tr -d '\r')"
    # stderr may have the frame count and the warning of a slow frame
    # (src/stats.zig), which a busy runner prints. Any other line fails.
    if [ "$got" = "$want" ] && ! grep -vE '^(frames: |ztk: slow frame )' "$work/err" | grep -q .; then
        echo "ok: $want"
    else
        echo "FAIL: want $want, got $got"
        cat "$work/err"
        fail=1
    fi
}
run="$ztk --headless $work/check.tcl"
check "tab=general focus=none columns=2" $run
check "tab=tree focus=none columns=2" $run tab=tree
check "tab=canvas focus=none columns=2" $run tab=canvas
check "tab=general focus=name columns=2" $run focus=entry
check "tab=general focus=fruit columns=2" $run menu=1
check "tab=general focus=none columns=1" $run size=390x844
check "tab=tree focus=none columns=1" env ZTK_GALLERY="tab=tree size=390x844" $ztk --headless --allow env $work/check.tcl
echo "tab=canvas" >"$work/gallery.state"
check "tab=canvas focus=none columns=2" $run
# examples/gallery.tcl on a low window (#2569): no card is cut, and the wheel
# over a card reaches the last one. The scrollbar of its card stays in sight.
cp "$root/examples/gallery.tcl" "$root/examples/gallery.css" "$work/"
cat >"$work/low.tcl" <<'TCL'
source gallery.tcl
wm geometry . 847x700
update
set t .cols.left.text.body.t
set whole [expr {[winfo height $t] >= [winfo reqheight $t]}]
set x [expr {[winfo rootx .cols.right.radios] + 10}]
set y [expr {[winfo rooty .cols.right.radios] + 10}]
for {set i 0} {$i < 30} {incr i} { ztk::inject . wheel $x $y -120; update }
after 1000 {
    set last [expr {[winfo rooty .cols.right.tree] + [winfo height .cols.right.tree] <= [winfo rooty .] + 700}]
    puts "whole=$whole last=$last"
    exit
}
TCL
check "whole=1 last=1" sh -c "cd '$work' && exec '$ztk' --headless low.tcl"
exit $fail
