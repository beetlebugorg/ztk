#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Builds the _tkinter of the local python3 against the Tcl 9 headers and
# the 9.0 or 9.1 libraries of libztk, and runs the Python programs of
# tests/libztk with it (ztk#884). No Linux Python links Tcl/Tk 9, so the
# test builds _tkinter from the CPython source of the same release.
#
# Use: tools/libztk/tkinter9.sh LEVEL [LIBDIR]
#
# LEVEL is 9.0 or 9.1. LIBDIR is the prefix of `zig build libztk
# -Dtcl-api=LEVEL -p LIBDIR`; without it, the script runs that build into
# a temporary folder.
#
# Steps: download _tkinter.c, tkappinit.c, tkinter.h, and
# clinic/_tkinter.c.h of the tag vX.Y.Z of python3, and tcl.h,
# tclDecls.h, tclPlatDecls.h, tclTomMath.h, and tclTomMathDecls.h of the
# tag core-9-0-4 or core-9-1-0 of Tcl, as tools/libztcl/api.sh of ztcl
# does. No CPython file goes into the repo. tk.h is the one of the level
# that the build installs. Then two builds of _tkinter:
#   plain  defines no macro, as a Linux distribution does;
#   brew   defines WITH_APPINIT and TCL_WITH_EXTERNAL_TOMMATH, as Homebrew
#          does, so the other set of bignum names gets a test. It needs
#          tommath.h of libtommath: TOMMATH_H, /usr/include/tommath.h, or a
#          download of libtommath 1.3.0.
# For each build: `nm -u` of the module must list no Tcl or Tk name that
# the libraries do not export, and hello.py, photo.py, version9.py, and tk9.py
# must give the output of their .want files, with ZTK_HEADLESS=1. The type
# checks of widgets.py must pass (ztk#885).
#
# TKINTER9_OUT=DIR keeps the plain _tkinter in DIR.
# A python3 with no tkinter package gets the one of the same tag.
# Needs: cc, curl, nm, the network, zig, and the internal headers of
# python3 (include/python3.X/internal).
# Exit status: 0 passed, 1 failed, 2 usage.
set -u
level="${1:-}"
case "$level" in
9.0) tag=core-9-0-4 patch=9.0.4 ;;
9.1) tag=core-9-1-0 patch=9.1.0 ;;
*)
    echo "usage: tools/libztk/tkinter9.sh 9.0|9.1 [LIBDIR]" >&2
    exit 2
    ;;
esac
root="$(cd "$(dirname "$0")/../.." && pwd)"
py="${PYTHON:-python3}"
tmp="$(mktemp -d)"
[ -n "${KEEP:-}" ] && echo "tmp: $tmp" || trap 'rm -rf "$tmp"' EXIT
fetch() { # url file
    curl -fsSL --retry 2 -o "$2" "$1" 2>"$tmp/curl.log" || {
        echo "FAIL: no download of $1: $(cat "$tmp/curl.log")"
        exit 1
    }
}

# The libraries and tk.h of the level.
prefix="${2:-}"
if [ -z "$prefix" ]; then
    prefix="$tmp/out"
    if ! (cd "$root" && "${ZIG:-zig}" build libztk -Dtcl-api="$level" -p "$prefix" >"$tmp/build.log" 2>&1); then
        echo "FAIL: libztk $level does not build"
        tail -20 "$tmp/build.log"
        exit 1
    fi
fi
lib="$prefix/lib"
tcllib="$lib/libtcl$level.so"
tklib="$lib/libtcl9tk$level.so"
for f in "$tcllib" "$tklib" "$prefix/include/tk.h"; do
    [ -e "$f" ] || { echo "FAIL: $f is missing"; exit 1; }
done

# The CPython files at the tag of python3, and its headers.
ver="$("$py" -c 'import sys; print("%d.%d.%d" % sys.version_info[:3])')"
pyinc="$("$py" -c 'import sysconfig; print(sysconfig.get_paths()["include"])')"
suffix="$("$py" -c 'import sysconfig; print(sysconfig.get_config_var("EXT_SUFFIX"))')"
[ -d "$pyinc/internal" ] || { echo "FAIL: $pyinc/internal is missing: _tkinter needs the internal headers of Python"; exit 1; }
src="$tmp/src"
mkdir -p "$src/clinic"
for f in _tkinter.c tkappinit.c tkinter.h clinic/_tkinter.c.h; do
    fetch "https://raw.githubusercontent.com/python/cpython/v$ver/Modules/$f" "$src/$f"
done

# The tkinter package of the tag too, when python3 has none, as a
# python3 built with no Tk.
pkg=""
if ! "$py" -c 'import tkinter.ttk' 2>/dev/null; then
    pkg="$tmp/pkg"
    mkdir -p "$pkg/tkinter"
    for f in __init__ __main__ colorchooser commondialog constants dialog dnd filedialog font messagebox scrolledtext simpledialog ttk; do
        fetch "https://raw.githubusercontent.com/python/cpython/v$ver/Lib/tkinter/$f.py" "$pkg/tkinter/$f.py"
    done
fi

# The Tcl 9 headers of the level, and tk.h of the build.
inc="$tmp/include"
mkdir -p "$inc"
for h in tcl.h tclDecls.h tclPlatDecls.h tclTomMath.h tclTomMathDecls.h; do
    fetch "https://raw.githubusercontent.com/tcltk/tcl/$tag/generic/$h" "$inc/$h"
done
cp "$prefix/include/tk.h" "$inc/"

# tommath.h for the build brew.
tm="$tmp/tommath"
mkdir -p "$tm"
if [ -n "${TOMMATH_H:-}" ]; then
    cp "$TOMMATH_H" "$tm/"
elif [ -e /usr/include/tommath.h ]; then
    cp /usr/include/tommath.h "$tm/"
else
    fetch "https://raw.githubusercontent.com/libtom/libtommath/v1.3.0/tommath.h" "$tm/tommath.h"
fi

# The names that the libraries export.
nm -D --defined-only "$tcllib" "$tklib" | awk 'NF == 3 {print $3}' | sort -u >"$tmp/exports.txt"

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
for build in plain brew; do
    # With no WITH_APPINIT, _tkinter.c has its own Tcl_AppInit, so
    # tkappinit.c stays out.
    flags="" appinit=""
    [ $build = brew ] && flags="-DWITH_APPINIT=1 -DTCL_WITH_EXTERNAL_TOMMATH -I$tm" appinit="$src/tkappinit.c"
    out="$tmp/$build"
    mkdir -p "$out"
    mod="$out/_tkinter$suffix"
    # _tkinter uses internal headers of CPython, as in its own build.
    if ! cc -shared -fPIC -O2 -DPy_BUILD_CORE_MODULE $flags \
        -I"$pyinc" -I"$pyinc/internal" -I"$src" -I"$inc" \
        "$src/_tkinter.c" $appinit "$tcllib" "$tklib" -Wl,-rpath,"$lib" \
        -o "$mod" >"$tmp/cc.log" 2>&1; then
        echo "FAIL: $level $build: _tkinter does not build"
        grep -v -e warning -e note: -e "^ " "$tmp/cc.log" | tail -8
        fail=1
        continue
    fi
    # TKINTER9_OUT=DIR keeps the module of the build plain, with the
    # tkinter package when the script fetched one, for
    # tools/libztk/cpython-tests.sh.
    if [ $build = plain ] && [ -n "${TKINTER9_OUT:-}" ]; then
        mkdir -p "$TKINTER9_OUT" && cp "$mod" "$TKINTER9_OUT/"
        [ -n "$pkg" ] && cp -r "$pkg/tkinter" "$TKINTER9_OUT/"
    fi
    # Each Tcl and Tk name that the module imports must be in the libraries.
    nm -u "$mod" | awk '{print $NF}' | grep -E '^(Tcl|Tk|mp_)' | sort -u >"$tmp/imports.txt"
    missing="$(comm -23 "$tmp/imports.txt" "$tmp/exports.txt")"
    if [ -z "$missing" ]; then
        echo "PASS: $level $build: nm -u lists $(wc -l <"$tmp/imports.txt" | tr -d ' ') names, each exported"
    else
        echo "FAIL: $level $build: imports that the libraries do not export:"
        printf '  %s\n' $missing
        fail=1
    fi
    for t in hello photo version9 tk9; do
        py_file="$root/tests/libztk/$t.py"
        want="$root/tests/libztk/$t.want"
        if [ $t = version9 ]; then
            printf 'TkVersion %s TclVersion %s\npatchlevel %s %s\n' "$level" "$level" "$patch" "$patch" >"$tmp/$t.want"
            want="$tmp/$t.want"
        elif [ $t = tk9 ]; then
            printf '%s ok\n' strict tilde home namespace listbox text entry windowingsystem classname >"$tmp/$t.want"
            want="$tmp/$t.want"
        elif [ $t = hello ]; then
            sed "s/^tk_version 8.6 /tk_version $level /" "$want" >"$tmp/$t.want"
            want="$tmp/$t.want"
        fi
        got="$(cd "$tmp" && ZTK_HEADLESS=1 ZTK_NO_ANIMATION=1 PYTHONPATH="$out${pkg:+:$pkg}" \
            timeout 60 "$py" "$py_file" 2>&1)"
        check "$level $build: $t.py" "$want" "$got"
    done
    # The first line of widgets.py is a time, so only the last line counts.
    echo "types ok" >"$tmp/widgets.want"
    got="$(cd "$tmp" && ZTK_HEADLESS=1 ZTK_NO_ANIMATION=1 PYTHONPATH="$out${pkg:+:$pkg}" \
        timeout 60 "$py" "$root/tests/libztk/widgets.py" --exit 2>&1 | tail -1)"
    check "$level $build: the types of widgets.py" "$tmp/widgets.want" "$got"
done
exit $fail
