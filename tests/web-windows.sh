#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs tests/web-windows.tcl: a dialog, a menu, and the list of a
# combobox of a web app in a small frame draw past the frame on their
# layers and take clicks (ztk#1397). It needs a ztcl with the package
# ztcl::browser: give its path as the argument or in ZTCL_BROWSER.
# Use: tests/web-windows.sh [ztcl]     (after: zig build wasm)
# Exit status: 0 pass, 1 fail, 77 when a tool, the package, or the build is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztcl="${1:-${ZTCL_BROWSER:-ztcl}}"
command -v "$ztcl" >/dev/null 2>&1 || { echo "SKIP: no ztcl with ztcl::browser (give its path or set ZTCL_BROWSER)"; exit 77; }
exec timeout 200 "$ztcl" --allow file,channels,socket,package,clock,event,exec --tclsh "$root/tests/web-windows.tcl"
