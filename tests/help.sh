#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Checks --help, -h, and an unknown flag of the ztk program and of
# `ztk bundle` (the exit code and the first line), and the capabilities
# that a script has with no flag. No check opens a window
# or needs a display, so the script runs on each system.
# Use: tests/help.sh [ztk]      (after: zig build)
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
fail=0
check() {
    if [ "$2" = "$3" ]; then echo "ok: $1"; else echo "FAIL: $1 (got '$2', want '$3')"; fail=1; fi
}
for flag in --help -h; do
    out="$("$ztk" $flag 2>/dev/null)"; code=$?
    check "$flag status" "$code" "0"
    check "$flag first line" "$(printf '%s\n' "$out" | head -1)" "usage: ztk [flags] script.tcl [arguments]"
    case "$out" in *"--allow a,b"*"--help, -h"*) echo "ok: $flag prints each flag" ;; *) echo "FAIL: $flag does not print the flags: $out"; fail=1 ;; esac
    check "$flag prints no error text" "$("$ztk" $flag 2>&1 >/dev/null)" ""
    out="$("$ztk" bundle $flag 2>/dev/null)"; code=$?
    check "bundle $flag status" "$code" "0"
    check "bundle $flag first line" "$(printf '%s\n' "$out" | head -1 | cut -c1-29)" "usage: ztk bundle -o Name.app"
    out="$("$ztk" bundle -o x.app $flag main.tcl 2>/dev/null)"; code=$?
    check "bundle $flag after an option, status" "$code" "0"
done
out="$("$ztk" --nosuchflag 2>&1 >/dev/null)"; code=$?
check "unknown flag status" "$code" "2"
check "unknown flag first line" "$(printf '%s\n' "$out" | head -1)" "ztk: unknown flag --nosuchflag"
case "$out" in *"usage: ztk [flags] script.tcl"*) echo "ok: an unknown flag prints the usage" ;; *) echo "FAIL: an unknown flag prints no usage: $out"; fail=1 ;; esac
out="$("$ztk" bundle --nosuchflag 2>&1 >/dev/null)"; code=$?
check "bundle unknown flag status" "$code" "2"
check "bundle unknown flag first line" "$(printf '%s\n' "$out" | head -1)" "ztk bundle: unknown flag --nosuchflag"
# The capabilities with no flag: a script has the clock, and it has no
# socket command.
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
printf 'puts [expr {[clock seconds] > 1700000000}]\nputs [llength [info commands socket]]\nexit\n' > "$work/caps.tcl"
check "the clock is on with no flag, and socket is off" "$("$ztk" --headless "$work/caps.tcl" 2>/dev/null | tr '\n' ' ')" "1 0 "
# The hint of caphint of ztcl after the error of a script (ztk#1062): a
# built-in package that needs --allow package, and a command of a
# capability that is off. The message of Tcl comes first.
printf 'package require http 2\n' > "$work/http.tcl"
check "package require http prints the hint" "$("$ztk" --headless "$work/http.tcl" 2>&1 | head -2 | tr '\n' '/')" "can't find package http 2/  the package http is built in; turn on the capability with --allow package/"
printf 'thread::create {}\n' > "$work/thread.tcl"
check "thread::create prints the hint" "$("$ztk" --headless "$work/thread.tcl" 2>&1 | head -2 | tr '\n' '/')" "invalid command name \"thread::create\"/  thread::create needs the capability thread: start with --allow thread/"
printf 'catch {thread::create {}} m\nputs $m\nexit\n' > "$work/caught.tcl"
check "a caught error prints no hint" "$("$ztk" --headless "$work/caught.tcl" 2>&1 | tr '\n' '/')" "invalid command name \"thread::create\"/"
exit $fail
