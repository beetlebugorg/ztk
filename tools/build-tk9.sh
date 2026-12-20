#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Builds Tcl 9.1.0 and Tk 9.1.0 from their release tags into PREFIX, the
# oracle of the probes of Tk 9.1 (tests/canvas-diff.sh --oracle9 with wish9.1). It
# clones Tcl at core-9-1-0 into .tk-src/tcl-core-9-1-0, fetches Tk with
# tools/fetch-tk.tcl, and builds both static, with no Xft and no bidi,
# so it needs only the X11 headers and a C compiler.
# Use: tools/build-tk9.sh PREFIX
#      xvfb-run -a tests/canvas-diff.sh --oracle9 PREFIX/bin/wish9.1
set -eu
prefix="${1:?use: tools/build-tk9.sh PREFIX}"
mkdir -p "$prefix"
prefix="$(cd "$prefix" && pwd)"
root="$(cd "$(dirname "$0")/.." && pwd)"
src="$root/.tk-src"
mkdir -p "$src"
tcl="$src/tcl-core-9-1-0"
[ -d "$tcl" ] || git clone -q --depth 1 --branch core-9-1-0 https://github.com/tcltk/tcl "$tcl"
[ -d "$src/core-9-1-0" ] || tclsh "$root/tools/fetch-tk.tcl" core-9-1-0
jobs="$(nproc 2>/dev/null || echo 2)"
(cd "$tcl/unix" && ./configure -q --prefix="$prefix" --disable-shared && make -s -j"$jobs" && make -s install)
(cd "$src/core-9-1-0/unix" && ./configure -q --prefix="$prefix" --with-tcl="$tcl/unix" \
    --disable-shared --disable-xft --disable-bidi && make -s -j"$jobs" && make -s install)
echo "built $prefix/bin/wish9.1 and $prefix/bin/tclsh9.1"
