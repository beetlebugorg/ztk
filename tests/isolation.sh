#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Checks that a script of the ztk program starts an isolated thread
# (thread::create -isolation process): the program is the runner of the
# child process, which it starts with --iso-fd.
# Use: tests/isolation.sh      (after: zig build)
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="$root/zig-out/bin/ztk"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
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
check "an isolated thread with the files of the host" "$($cap "$ztk" --headless --allow thread "$work/host.tcl" 2>&1)" "42"
cat >"$work/root.tcl" <<'TCL'
set t [thread::create -isolation process {thread::wait}]
puts [thread::send $t {file exists root.tcl}]
exit 0
TCL
check "an isolated thread in the root folder" "$($cap "$ztk" --headless --allow thread --root "$work" "$work/root.tcl" 2>&1)" "1"
exit "$fail"
