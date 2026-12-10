#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks that a script of the ztk program starts an isolated thread
# (thread::create -isolation process): the program is the runner of the
# child process, which it starts with --iso-fd. A dynamic ztk (the Debug
# build) and a static ztk (-Dtarget=x86_64-linux-musl) both must pass.
# Use: tests/isolation.sh [ztk ...]      (default: zig-out/bin/ztk, after: zig build)
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
[ $# -gt 0 ] || set -- "$root/zig-out/bin/ztk"
for ztk in "$@"; do
    [ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
done
cap=""
command -v systemd-run >/dev/null 2>&1 && cap="systemd-run --user --scope -q -p MemoryMax=2G -p MemorySwapMax=0 --"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
fail=0
check() {
    if [ "$2" = "$3" ]; then echo "ok: $1"; else echo "FAIL: $1 (got '$2', want '$3')"; fail=1; fi
}
cat >"$work/host.tcl" <<'TCL'
set t [thread::create -isolation process -files host {thread::wait}]
puts [thread::send $t {expr {6*7}}]
thread::release $t
exit 0
TCL
cat >"$work/root.tcl" <<'TCL'
set t [thread::create -isolation process {thread::wait}]
puts [thread::send $t {file exists root.tcl}]
exit 0
TCL
for ztk in "$@"; do
    check "$ztk: an isolated thread with the files of the host" "$($cap "$ztk" --headless --allow thread "$work/host.tcl" 2>&1)" "42"
    check "$ztk: an isolated thread in the root folder" "$($cap "$ztk" --headless --allow thread --root "$work" "$work/root.tcl" 2>&1)" "1"
done
exit "$fail"
