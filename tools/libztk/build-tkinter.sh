#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Builds Python's _tkinter against libztk, for a python3 with no _tkinter
# or one that links another Tk, such as Homebrew's python on macOS. It
# fetches _tkinter.c, tkappinit.c, and their headers from CPython at the
# tag of the version of python3, and writes _tkinter.<suffix> in OUT,
# with an rpath to LIBDIR. Then: PYTHONPATH=OUT python3 app.py
# Use: tools/libztk/build-tkinter.sh [python3] [libdir] [out]
# Needs: cc, curl, the network, and the Tcl headers of libztcl in
# TCL_INCLUDE (default ../ztcl/packaging/libztcl/include).
set -eu
root="$(cd "$(dirname "$0")/../.." && pwd)"
py="${1:-python3}"
lib="${2:-$root/zig-out/lib}"
out="${3:-$root/zig-out/tkinter}"
tclinc="${TCL_INCLUDE:-$root/../ztcl/packaging/libztcl/include}"
[ -e "$tclinc/tcl.h" ] || { echo "no tcl.h in $tclinc: set TCL_INCLUDE" >&2; exit 1; }
ver="$("$py" -c 'import sys; print("%d.%d.%d" % sys.version_info[:3])')"
inc="$("$py" -c 'import sysconfig; print(sysconfig.get_paths()["include"])')"
suffix="$("$py" -c 'import sysconfig; print(sysconfig.get_config_var("EXT_SUFFIX"))')"
src="$(mktemp -d)"
trap 'rm -rf "$src"' EXIT
mkdir -p "$src/clinic" "$out"
base="https://raw.githubusercontent.com/python/cpython/v$ver/Modules"
for f in _tkinter.c tkappinit.c tkinter.h clinic/_tkinter.c.h; do
    curl -sfL -o "$src/$f" "$base/$f"
done
case "$(uname)" in
Darwin) undef="-undefined dynamic_lookup"; ext=dylib ;;
*) undef=""; ext=so ;;
esac
# _tkinter uses internal headers of CPython, as in its own build.
cc -shared -fPIC -O2 $undef -DPy_BUILD_CORE_MODULE -DWITH_APPINIT=1 \
    -I"$inc" -I"$inc/internal" -I"$src" -I"$tclinc" -I"$root/packaging/libztk/include" \
    "$src/_tkinter.c" "$src/tkappinit.c" \
    "$lib/libtcl8.6.$ext" "$lib/libtk8.6.$ext" -Wl,-rpath,"$lib" \
    -o "$out/_tkinter$suffix"
echo "$out/_tkinter$suffix"
