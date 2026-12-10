#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Tests the wheel of ztk-tkinter (ztk#886, ztk#890) with each Python: a
# new venv, pip install of the wheel with no network, then
#   - python -m ztk_tkinter prints the level and our libraries;
#   - tests/libztk/hello.py and tclonly.py give their .want output, with
#     the level of the Python in the line tk_version;
#   - tests/libztk/modules.py finds our Tcl and Tk libraries in the
#     process, and the stock ones with ZTK_TKINTER=0;
#   - tests/libztk/photo.py when pip can install Pillow.
# tests/libztk/level.py checks the level rule with fake files.
#
# Use: tests/ztk-tkinter.sh WHEEL PYTHON...
# WHEEL comes from tools/libztk/wheel.tcl. Each PYTHON is a python
# program, such as the python.exe of python.org 3.13 or 3.14 on Windows,
# or /usr/bin/python3 on Linux.
# Exit status: 0 passed, 1 failed, 2 usage.
set -u
[ $# -ge 2 ] || { echo "use: tests/ztk-tkinter.sh WHEEL PYTHON..." >&2; exit 2; }
root="$(cd "$(dirname "$0")/.." && pwd)"
wheel="$1"
shift
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fail=0
win=0
case "$(uname)" in MINGW* | MSYS* | CYGWIN*) win=1 ;; esac
# A path as the Python of the system reads it.
native() { if [ $win = 1 ]; then cygpath -m "$1"; else echo "$1"; fi; }
check() { # name want-text got-text
    if [ "$2" = "$3" ]; then
        echo "PASS: $1"
    else
        echo "FAIL: $1"
        printf '%s\n' "$2" >"$tmp/want.txt"
        printf '%s\n' "$3" | diff "$tmp/want.txt" - | head -20
        fail=1
    fi
}
t="$root/tests/libztk"
n=0
for py in "$@"; do
    n=$((n + 1))
    venv="$tmp/venv$n"
    if ! "$py" -m venv "$(native "$venv")" >"$tmp/venv.log" 2>&1; then
        echo "FAIL: $py: no venv"; cat "$tmp/venv.log"; fail=1; continue
    fi
    vpy="$venv/bin/python"
    [ $win = 1 ] && vpy="$venv/Scripts/python.exe"
    name="$("$vpy" -c 'import sys; print("Python %d.%d.%d" % sys.version_info[:3])' | tr -d '\r')"
    if ! "$vpy" -m pip install -q --no-index --disable-pip-version-check "$(native "$wheel")" >"$tmp/pip.log" 2>&1; then
        echo "FAIL: $name: pip install"; cat "$tmp/pip.log"; fail=1; continue
    fi
    run() { (cd "$tmp" && env ZTK_HEADLESS=1 ZTK_NO_ANIMATION=1 "$@" 2>&1 | tr -d '\r'); }
    info="$(run "$vpy" -m ztk_tkinter)"
    level="$(printf '%s\n' "$info" | awk '$1 == "level" {print $2}')"
    if printf '%s\n' "$info" | grep -q "^library .*ztk_tkinter"; then
        echo "PASS: $name: python -m ztk_tkinter gives $level"
    else
        echo "FAIL: $name: python -m ztk_tkinter"; printf '%s\n' "$info"; fail=1; continue
    fi
    check "$name: hello.py" "$(sed "1s/^tk_version 8.6/tk_version $level/" "$t/hello.want")" "$(run "$vpy" "$(native "$t/hello.py")")"
    check "$name: tclonly.py" "$(cat "$t/tclonly.want")" "$(run "$vpy" "$(native "$t/tclonly.py")")"
    check "$name: modules.py" "ours 2" "$(run "$vpy" "$(native "$t/modules.py")")"
    got="$(run env ZTK_TKINTER=0 "$vpy" "$(native "$t/modules.py")")"
    case "$got" in stock\ *) echo "PASS: $name: ZTK_TKINTER=0 gives the stock Tcl" ;; *) echo "FAIL: $name: ZTK_TKINTER=0: $got"; fail=1 ;; esac
    if "$vpy" -m pip install -q --disable-pip-version-check pillow >/dev/null 2>&1; then
        check "$name: photo.py" "$(cat "$t/photo.want")" "$(run "$vpy" "$(native "$t/photo.py")")"
    else
        echo "SKIP: $name: photo.py: pip cannot install Pillow"
    fi
done
check "level.py" "$(cat "$t/level.want")" "$(cd "$tmp" && "$1" -I "$(native "$t/level.py")" 2>&1 | tr -d '\r')"
exit $fail
