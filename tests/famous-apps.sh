#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs the famous Tcl/Tk apps of tests/apps on the headless backend: the
# widget demo of Tk, tkcon, the BWidget demo, the Tablelist demos, the
# tklib examples, gitk, git gui, TkDiff, danmaku.tcl, Featherweight, and
# the tiny spreadsheet of the Tcler's Wiki. Each script drives its app
# with ztk::inject and prints "ok" or "FAIL" for each check.
# tools/fetch-apps.tcl downloads the pinned releases first. git gui is the
# one of the installed git, and its runs are skipped when it is not
# installed. docs/dev/apps.md has the table of results.
# Use: tests/famous-apps.sh [shots folder]      (after: zig build)
# Exit status: 0 pass, 1 fail, 77 when ztk is not built.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="$root/zig-out/bin/ztk"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
tclsh "$root/tools/fetch-apps.tcl" > /dev/null || exit 1
src="$root/.apps-src"
shots="${1:-}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home"
fail=0
# One app run: a name for the report, then the script and its arguments.
# A script exits with status 77 when its app is not installed.
run() {
    name="$1"
    shift
    echo "== $name"
    (cd "$work" && HOME="$work/home" timeout 300 "$ztk" --headless --windowingsystem x11 \
        --allow package,clock,event,env,exec,interp "$@" > "$work/out" 2>&1)
    code=$?
    grep -v '^frames: \|slow frame' "$work/out"
    [ "$code" -eq 77 ] && return
    if [ "$code" -ne 0 ] || ! grep -q '^fails: 0$' "$work/out"; then
        echo "FAIL: $name (status $code)"
        fail=1
    fi
}
apps="$root/tests/apps"
run "Tk widget demo" "$apps/tk-widget.tcl" "$src/tk/tk8.6.16" "$shots"
run "tkcon" "$apps/tkcon.tcl" "$src/tkcon/tkcon-2.5" "$shots"
run "BWidget demo" "$apps/bwidget.tcl" "$src/bwidget/bwidget-1.10.1" "$shots"
# Tablelist 7.12 takes SVG images for a Tk of 8.7 or later: its demos
# run on Tcl and Tk 9.1, the default of ztk, with the SVG photo format
# (src/base/svg.zig).
for demo in dirViewer styles embeddedWindows config browse browseTree; do
    run "Tablelist $demo" "$apps/tablelist.tcl" "$src/tablelist/tablelist7.12" "$demo" "$shots"
done
run "tklib widgets" "$apps/tklib.tcl" "$src/tklib/tklib-0.9" widgets "$shots"
for n in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19; do
    run "tklib plotdemos$n" "$apps/tklib.tcl" "$src/tklib/tklib-0.9" "plotchart/plotdemos$n.tcl" "$shots"
done
# The canvas examples. The edit demos need snit and cache::async of
# tcllib. puzzle and osm need the Img package, and the other diagrams
# need a package Diagrams that tklib 0.9 does not ship: wish fails on
# them too.
for ex in crosshairs_for_axes crosshairs_for_multixyplot crosshairs_scaled \
    demo_draghigh demo_editcircle demo_editpoints demo_editpoly \
    demo_editpolyclosed demo_editpolyclosedconvex demo_editquad \
    demo_editquadconvex demo_editrect city; do
    run "tklib $ex" "$apps/tklib.tcl" "$src/tklib/tklib-0.9" "canvas/$ex.tcl" "$shots" "$src/tcllib/tcllib-2.0"
done
run "tklib draw_circle" "$apps/tklib.tcl" "$src/tklib/tklib-0.9" diagrams/draw_circle.tcl "$shots"
rm -rf "$work/repo" && mkdir "$work/repo"
run "gitk" "$apps/gitk.tcl" "$src/git/git-2.56.0" "$work/repo" "$shots"
for level in 8.6 9.1; do
    rm -rf "$work/git-gui" && mkdir "$work/git-gui"
    run "git gui, Tcl $level" --tcl "$level" "$apps/git-gui.tcl" "$work/git-gui" "$shots"
done
# TkDiff 5.7 asks for Tk 8.5 or later before 9, so it runs on Tcl and Tk 8.6.
rm -rf "$work/tkdiff" && mkdir "$work/tkdiff"
run "TkDiff" --tcl 8.6 "$apps/tkdiff.tcl" "$src/tkdiff/tkdiff-5-7" "$work/tkdiff" "$shots"
run "danmaku.tcl" "$apps/danmaku.tcl" "$src/danmaku/danmaku.tcl-d8a2a1b348cae9b2e9fdd16be18d23fb0c0ce546" "$shots"
rm -rf "$work/featherweight" && mkdir "$work/featherweight"
run "Featherweight" "$apps/featherweight.tcl" "$src/featherweight/featherweight-v0.2.0" "$src/tcllib/tcllib-2.0" "$work/featherweight" "$shots"
run "tiny spreadsheet" "$apps/tinyexcel.tcl" "$src/tinyexcel/tinyexcel.tcl" "$shots"
exit "$fail"
