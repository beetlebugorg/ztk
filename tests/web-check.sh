#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs the web check of ztk bundle (ztk#1025). The app of tests/webcheck
# gives the finding of the scan at line 8 of main.tcl, no finding for
# the open behind a guard or for a word in a label, and the finding of
# the run in lib/util.tcl, with exit code 1. examples/observe-mock reads
# app.css with open, which the web build has for the files of the app
# (ztk#1047): it gives no finding and exit code 0.
# Use: tests/web-check.sh [ztk]
set -eu
ztk="${1:-zig-out/bin/ztk}"
case "$ztk" in /*) ;; *) ztk="$PWD/$ztk" ;; esac
out="$(cd tests/webcheck && "$ztk" bundle --target web --check main.tcl lib 2>&1)" && {
    echo "web-check: the app of tests/webcheck passed" >&2
    exit 1
}
for want in \
    'main.tcl:9    set f [open [file join $::here data.txt] w]' \
    'lib/util.tcl:5  set where [$how normalize x]' \
    '    (procedure "go" line 3)' \
    '2 findings in 2 files; no zip written'; do
    printf '%s\n' "$out" | grep -qF -- "$want" || {
        printf 'web-check: no line "%s" in:\n%s\n' "$want" "$out" >&2
        exit 1
    }
done
if printf '%s\n' "$out" | grep -q 'glob\|label'; then
    printf 'web-check: a finding behind a guard or in a label:\n%s\n' "$out" >&2
    exit 1
fi
out="$(cd examples/observe-mock && "$ztk" bundle --target web --check main.tcl data.tcl charts.tcl app.css 2>&1)" || {
    printf 'web-check: examples/observe-mock:\n%s\n' "$out" >&2
    exit 1
}
[ "$out" = "no findings" ] || { printf 'web-check: examples/observe-mock: %s\n' "$out" >&2; exit 1; }
echo "web-check: ok"
