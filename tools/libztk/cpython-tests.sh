#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs the tkinter tests of CPython, Lib/test/test_tkinter and
# Lib/test/test_ttk, on the 9.0 or 9.1 level of libztk (ztk#885).
#
# Use: tools/libztk/cpython-tests.sh LEVEL [LIBDIR]
#
# LEVEL and LIBDIR are those of tools/libztk/tkinter9.sh, which builds
# the _tkinter of python3 (the build with no macro) and checks it first.
# Then a sparse clone of the tag vX.Y.Z of python3 from github.com gives
# Lib/test and Lib/tkinter in a temporary folder; no CPython file goes
# into the repo. Each test file runs alone with `python3 -m test -u gui
# -v` and ZTK_HEADLESS=1. The script prints a row for each file, the
# tests that ran and the lines `ok` of the verbose output, as in the
# table of docs/python-tkinter.md, and the total. A test with subtests
# counts once. LOGDIR=DIR keeps the output of each file in DIR.
#
# Needs: what tkinter9.sh needs, and git.
# Exit status: 0 when each file ran, 1 when a step failed, 2 usage.
set -u
level="${1:-}"
case "$level" in
9.0 | 9.1) ;;
*)
    echo "usage: tools/libztk/cpython-tests.sh 9.0|9.1 [LIBDIR]" >&2
    exit 2
    ;;
esac
root="$(cd "$(dirname "$0")/../.." && pwd)"
py="${PYTHON:-python3}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mod="$tmp/mod"
TKINTER9_OUT="$mod" sh "$root/tools/libztk/tkinter9.sh" "$@" >"$tmp/tkinter9.log" 2>&1
ls "$mod"/_tkinter* >/dev/null 2>&1 || { echo "FAIL: no _tkinter from tkinter9.sh"; tail -20 "$tmp/tkinter9.log"; exit 1; }
grep -q FAIL "$tmp/tkinter9.log" && { echo "note: tkinter9.sh $level failed a check:"; grep FAIL "$tmp/tkinter9.log"; }
ver="$("$py" -c 'import sys; print("%d.%d.%d" % sys.version_info[:3])')"
src="$tmp/cpython"
if ! { git clone -q --depth 1 --filter=blob:none --sparse -c advice.detachedHead=false \
    -b "v$ver" https://github.com/python/cpython "$src" &&
    git -C "$src" sparse-checkout set --no-cone '/Lib/test/*' '/Lib/tkinter/*'; } >"$tmp/git.log" 2>&1; then
    echo "FAIL: no clone of CPython v$ver"; tail -5 "$tmp/git.log"; exit 1
fi
logs="${LOGDIR:-$tmp/logs}"
mkdir -p "$logs"
echo "| Test file | Tests | Pass on ztk $level |"
echo "|---|---:|---:|"
total=0 pass=0 fail=0
for f in "$src"/Lib/test/test_tkinter/test_*.py "$src"/Lib/test/test_ttk/test_*.py; do
    name="$(basename "$(dirname "$f")").$(basename "$f" .py)"
    (cd "$tmp" && ZTK_HEADLESS=1 ZTK_NO_ANIMATION=1 PYTHONPATH="$mod:$src/Lib" \
        timeout 600 "$py" -m test -u gui -v "$name" >"$logs/$name.log" 2>&1)
    ran="$(sed -n 's/^Ran \([0-9]*\) tests\{0,1\}.*/\1/p' "$logs/$name.log" | tail -1)"
    ok="$(grep -c ' \.\.\. ok$' "$logs/$name.log")"
    [ -n "$ran" ] || { ran="?"; fail=1; }
    echo "| $name | $ran | $ok |"
    [ "$ran" = "?" ] || total=$((total + ran))
    pass=$((pass + ok))
done
echo "| Total | $total | $pass |"
exit $fail
