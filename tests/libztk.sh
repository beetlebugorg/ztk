#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Runs a C program and the Python programs of tkinter on libztk with the
# headless backend, and compares their output with the files .want
# beside them.
# Use: tests/libztk.sh [libdir]   (default zig-out/lib, from zig build libztk)
# On macOS, python3 needs a _tkinter built against libztk: set TKINTER_DIR
# to the folder of tools/libztk/build-tkinter.sh. With no such _tkinter,
# only the C program runs.
# Exit status: 0 passed, 1 failed, 77 when nothing could run.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
lib="${1:-$root/zig-out/lib}"
case "$(uname)" in
Darwin) ext=dylib; libvar=DYLD_LIBRARY_PATH ;;
MINGW* | MSYS* | CYGWIN*) ext=dll ;;
*) ext=so; libvar=LD_LIBRARY_PATH ;;
esac
if [ "$ext" = dll ]; then
    # Windows: tcl86t.dll and tk86t.dll are in zig-out/bin, and their
    # import libraries in zig-out/lib. zig cc builds the programs.
    [ -e "$lib/tk86t.lib" ] || { echo "SKIP: build libztk first: zig build libztk"; exit 77; }
    bin="$lib/../bin"
    cc="${CC:-zig cc}"
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' EXIT
    fail=0
    for t in hello abi win; do
        if $cc -o "$tmp/$t.exe" -I"$root/bindings/c" "$root/tests/libztk/$t.c" "$lib/tcl86t.lib" "$lib/tk86t.lib" 2>"$tmp/cc.log"; then
            # win.c opens a Win32 window, withdrawn; the others run headless.
            headless=1
            [ "$t" = win ] && headless=0
            got="$(cd "$bin" && ZTK_HEADLESS=$headless ZTK_NO_ANIMATION=1 timeout 60 "$tmp/$t.exe" 2>&1 | tr -d '\r')"
            if [ "$got" = "$(cat "$root/tests/libztk/${t}_c.want")" ]; then
                echo "PASS: $t.c"
            else
                echo "FAIL: $t.c"
                printf '%s\n' "$got" | diff "$root/tests/libztk/${t}_c.want" - | head -20
                fail=1
            fi
        else
            echo "FAIL: $t.c does not build"; head -20 "$tmp/cc.log"; fail=1
        fi
    done
    # The _tkinter of python.org loads the Tcl and Tk DLLs beside it (ztk#890).
    echo "SKIP: tkinter on Windows (ztk#890)"
    exit $fail
fi
[ -e "$lib/libtk8.6.$ext" ] || { echo "SKIP: build libztk first: zig build libztk"; exit 77; }
# timeout is missing on macOS: perl stops a program after 60 s.
limit() {
    if command -v timeout >/dev/null; then timeout 60 "$@"; else perl -e 'alarm 60; exec @ARGV' "$@"; fi
}
fail=0
check() { # name want got
    if [ "$3" = "$(cat "$2")" ]; then
        echo "PASS: $1"
    else
        echo "FAIL: $1"
        printf '%s\n' "$3" | diff "$2" - | head -20
        fail=1
    fi
}
# A C program that links libtcl8.6 and libtk8.6 by name.
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
if cc -o "$tmp/hello" "$root/tests/libztk/hello.c" "$lib/libtcl8.6.$ext" "$lib/libtk8.6.$ext" -Wl,-rpath,"$lib" 2>"$tmp/cc.log"; then
    check hello.c "$root/tests/libztk/hello_c.want" "$(limit env ZTK_HEADLESS=1 ZTK_NO_ANIMATION=1 "$tmp/hello" 2>&1)"
else
    echo "FAIL: hello.c does not build"; head -20 "$tmp/cc.log"; fail=1
fi
# The native C ABI (bindings/c/ztk.h) on a notebook.
if cc -o "$tmp/abi" -I"$root/bindings/c" "$root/tests/libztk/abi.c" "$lib/libtcl8.6.$ext" "$lib/libtk8.6.$ext" -Wl,-rpath,"$lib" 2>"$tmp/cc.log"; then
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
