#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs a C program and the Python programs of tkinter on libztk with the
# headless backend, and compares their output with the files .want
# beside them.
# Use: tests/libztk.sh [libdir]   (default zig-out/lib, from zig build
# libztk -Dtcl-api=8.6 and zig build libztk)
# On macOS, python3 needs a _tkinter built against libztk: set TKINTER_DIR
# to the folder of tools/libztk/build-tkinter.sh. With no such _tkinter,
# only the C program runs.
# The folder can have the libraries of each level of -Dtcl-api (8.6,
# 9.0, 9.1, ztk#883): version.c runs on each level there, and the other
# programs on 8.6. 9.1 is the default level (ztk#2368), so the 8.6
# programs need a build with -Dtcl-api=8.6.
# Exit status: 0 passed, 1 failed, 77 when nothing could run.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
lib="${1:-$root/zig-out/lib}"
case "$(uname)" in
Darwin) ext=dylib; libvar=DYLD_LIBRARY_PATH ;;
MINGW* | MSYS* | CYGWIN*) ext=dll ;;
*) ext=so; libvar=LD_LIBRARY_PATH ;;
esac
fail=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
# The names of the Tcl and Tk libraries of a level, as _tkinter links them.
names() { # level -> "tcl tk"
    if [ "$ext" = dll ]; then
        case "$1" in 8.6) echo "tcl86t tk86t" ;; 9.0) echo "tcl90 tcl9tk90" ;; 9.1) echo "tcl91 tcl9tk91" ;; esac
    else
        case "$1" in 8.6) echo "tcl8.6 tk8.6" ;; *) echo "tcl$1 tcl9tk$1" ;; esac
    fi
}
# The line of version.c at a level: tk_version, tk_patchLevel, package
# provide Tk, and info patchlevel.
want_version() {
    case "$1" in 8.6) echo "8.6 8.6.16 8.6.16 8.6.16" ;; 9.0) echo "9.0 9.0.4 9.0.4 9.0.4" ;; 9.1) echo "9.1 9.1.0 9.1.0 9.1.0" ;; esac
}
levels=""
for v in 8.6 9.0 9.1; do
    set -- $(names $v)
    if [ "$ext" = dll ]; then f="$lib/$2.lib"; else f="$lib/lib$2.$ext"; fi
    [ -e "$f" ] && levels="$levels $v"
done
[ -n "$levels" ] || { echo "SKIP: build libztk first: zig build libztk"; exit 77; }
if [ "$ext" = dll ]; then
    # Windows: the DLLs are in zig-out/bin, and their import libraries in
    # zig-out/lib. zig cc builds the programs.
    bin="$lib/../bin"
    cc="${CC:-zig cc}"
    run() { # name tcl tk headless
        if $cc -o "$tmp/$1.exe" -I"$lib/../include" -I"$root/bindings/c" "$root/tests/libztk/$1.c" "$lib/$2.lib" "$lib/$3.lib" 2>"$tmp/cc.log"; then
            (cd "$bin" && ZTK_HEADLESS=$4 ZTK_NO_ANIMATION=1 timeout 60 "$tmp/$1.exe" 2>&1 | tr -d '\r')
        else
            echo "does not build"; head -20 "$tmp/cc.log"
        fi
    }
    for v in $levels; do
        set -- $(names $v)
        got="$(run version "$1" "$2" 1)"
        if [ "$got" = "$(want_version $v)" ]; then echo "PASS: version.c $v"; else echo "FAIL: version.c $v: $got"; fail=1; fi
    done
    case "$levels" in *8.6*) ;; *) exit $fail ;; esac
    for t in hello abi win; do
        # win.c opens a Win32 window, withdrawn; the others run headless.
        headless=1
        [ "$t" = win ] && headless=0
        got="$(run $t tcl86t tk86t $headless)"
        if [ "$got" = "$(cat "$root/tests/libztk/${t}_c.want")" ]; then
            echo "PASS: $t.c"
        else
            echo "FAIL: $t.c"
            printf '%s\n' "$got" | diff "$root/tests/libztk/${t}_c.want" - | head -20
            fail=1
        fi
    done
    # The _tkinter of python.org links the DLLs of its own folder by name,
    # so tkinter runs on libztk through the wheel: tests/ztk-tkinter.sh.
    echo "SKIP: tkinter on Windows: tests/ztk-tkinter.sh tests the wheel"
    exit $fail
fi
# timeout is missing on macOS: perl stops a program after 60 s.
limit() {
    if command -v timeout >/dev/null; then timeout 60 "$@"; else perl -e 'alarm 60; exec @ARGV' "$@"; fi
}
check() { # name want got
    if [ "$3" = "$(cat "$2")" ]; then
        echo "PASS: $1"
    else
        echo "FAIL: $1"
        printf '%s\n' "$3" | diff "$2" - | head -20
        fail=1
    fi
}
for v in $levels; do
    set -- $(names $v)
    if cc -o "$tmp/version" "$root/tests/libztk/version.c" "$lib/lib$1.$ext" "$lib/lib$2.$ext" -Wl,-rpath,"$lib" 2>"$tmp/cc.log"; then
        got="$(limit env ZTK_HEADLESS=1 ZTK_NO_ANIMATION=1 "$tmp/version" 2>&1)"
        if [ "$got" = "$(want_version $v)" ]; then echo "PASS: version.c $v"; else echo "FAIL: version.c $v: $got"; fail=1; fi
    else
        echo "FAIL: version.c $v does not build"; head -20 "$tmp/cc.log"; fail=1
    fi
done
case "$levels" in *8.6*) ;; *) exit $fail ;; esac
# A C program that links libtcl8.6 and libtk8.6 by name.
if cc -o "$tmp/hello" "$root/tests/libztk/hello.c" "$lib/libtcl8.6.$ext" "$lib/libtk8.6.$ext" -Wl,-rpath,"$lib" 2>"$tmp/cc.log"; then
    check hello.c "$root/tests/libztk/hello_c.want" "$(limit env ZTK_HEADLESS=1 ZTK_NO_ANIMATION=1 "$tmp/hello" 2>&1)"
else
    echo "FAIL: hello.c does not build"; head -20 "$tmp/cc.log"; fail=1
fi
# Tk_CreateWindow, Tcl_CreateCommand, and the file of ZTK_SCRIPT.
if cc -o "$tmp/crtwin" "$root/tests/libztk/crtwin.c" "$lib/libtcl8.6.$ext" "$lib/libtk8.6.$ext" -Wl,-rpath,"$lib" 2>"$tmp/cc.log"; then
    check crtwin.c "$root/tests/libztk/crtwin_c.want" "$(limit env ZTK_HEADLESS=1 ZTK_NO_ANIMATION=1 ZTK_SCRIPT="$root/tests/libztk/crtwin.tcl" "$tmp/crtwin" 2>&1)"
else
    echo "FAIL: crtwin.c does not build"; head -20 "$tmp/cc.log"; fail=1
fi
# The native C ABI (bindings/c/ztk.h) on a notebook. zig build libztk
# puts ztk.h in the include folder beside lib; bindings/c has it only
# after zig build bindings, and the night run does no such build.
if cc -o "$tmp/abi" -I"$lib/../include" -I"$root/bindings/c" "$root/tests/libztk/abi.c" "$lib/libtcl8.6.$ext" "$lib/libtk8.6.$ext" -Wl,-rpath,"$lib" 2>"$tmp/cc.log"; then
    check abi.c "$root/tests/libztk/abi_c.want" "$(limit env ZTK_HEADLESS=1 ZTK_NO_ANIMATION=1 "$tmp/abi" 2>&1)"
else
    echo "FAIL: abi.c does not build"; head -20 "$tmp/cc.log"; fail=1
fi
# -I keeps PYTHONPATH and the user site out, so the folder of
# TKINTER_DIR goes on sys.path through -c.
pypath="${TKINTER_DIR:-}"
# The runner of a program: its path, after the folder for sys.path.
runner='import sys, runpy; d, f = sys.argv[1:3]; sys.argv = [f]; d and sys.path.insert(0, d); runpy.run_path(f, run_name="__main__")'
if ! python3 -I -c 'import sys; d = sys.argv[1]; d and sys.path.insert(0, d); import _tkinter' "$pypath" 2>/dev/null; then
    echo "SKIP: python3 has no _tkinter (macOS: tools/libztk/build-tkinter.sh, then TKINTER_DIR)"
    exit $fail
fi
for py in "$root"/tests/libztk/*.py; do
    want="${py%.py}.want"
    [ -e "$want" ] || continue
    got="$(limit env "$libvar=$lib" ZTK_HEADLESS=1 ZTK_NO_ANIMATION=1 python3 -I -c "$runner" "$pypath" "$py" 2>&1)"
    if [ "$got" = "pillow absent" ]; then
        echo "SKIP: $(basename "$py"): no Pillow"
    else
        check "$(basename "$py")" "$want" "$got"
    fi
done
exit $fail
