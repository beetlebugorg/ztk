#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks --help, -h, and an unknown flag of the ztk program and of
# `ztk bundle` (the exit code and the first line), `ztk help COMMAND`,
# a -- after the flags of `ztk run`, and the capabilities that a script
# has with no flag. No check opens a window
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
check "unknown flag prints no usage" "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" "2"
check "a mistyped flag names the flag" "$("$ztk" --headles 2>&1 | head -1)" "ztk: unknown flag --headles: did you mean --headless?"
check "a flag with = and a value" "$("$ztk" --scale=2 2>&1 | head -1)" "ztk: unknown flag --scale=2: did you mean --scale 2?"
out="$("$ztk" bundle --nosuchflag 2>&1 >/dev/null)"; code=$?
check "bundle unknown flag status" "$code" "2"
check "bundle unknown flag first line" "$(printf '%s\n' "$out" | head -1)" "ztk bundle: unknown flag --nosuchflag"
# The capabilities with no flag: a script has the clock, and it has no
# socket command.
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
printf 'puts [expr {[clock seconds] > 1700000000}]\nputs [llength [info commands socket]]\nexit\n' > "$work/caps.tcl"
check "the clock is on with no flag, and socket is off" "$("$ztk" --headless "$work/caps.tcl" 2>/dev/null | tr '\n' ' ')" "1 0 "
# `ztk help` and `ztk help COMMAND` print a usage, and an unknown command
# is a usage error (ztk#2353).
out="$(cd "$work" && "$ztk" help 2>/dev/null)"; code=$?
check "help status" "$code" "0"
check "help first line" "$(printf '%s\n' "$out" | head -1)" "usage: ztk [flags] script.tcl [arguments]"
for cmd in run test bundle runtime get sdk image; do
    out="$(cd "$work" && "$ztk" help $cmd 2>/dev/null)"; code=$?
    check "help $cmd status" "$code" "0"
    case "$out" in "usage: ztk $cmd"*) echo "ok: help $cmd prints its usage" ;; *) echo "FAIL: help $cmd: $out"; fail=1 ;; esac
done
(cd "$work" && "$ztk" help nosuch >/dev/null 2>&1); code=$?
check "help of an unknown command status" "$code" "2"
check "run --help first line" "$(cd "$work" && "$ztk" run --help 2>/dev/null | head -1)" "usage: ztk run [FOLDER] [flags] [--] [ARG...]"
# A -- after the flags of `ztk run` is not in $argv (ztk#2352).
mkdir "$work/proj"
printf 'format 1\nkind app\nname p\nversion 0.1.0\nmain main.tcl\n' > "$work/proj/ztcl.project"
printf 'puts [list $argv]\nexit\n' > "$work/proj/main.tcl"
check "run drops a -- after its flags" "$(cd "$work/proj" && "$ztk" run --headless -- --check 2>/dev/null)" "--check"
check "run keeps a -- after the first argument" "$(cd "$work/proj" && "$ztk" run --headless a -- b 2>/dev/null)" "{a -- b}"
check "doc of a Tcl command" "$(cd "$work" && "$ztk" doc lindex 2>/dev/null | head -1 | cut -c1-6)" "lindex"
check "doc of a ztk command" "$(cd "$work" && "$ztk" doc ztk::flex 2>/dev/null)" "ztk::flex: see https://beetlebug.org/ztk/commands/flex/"
check "doc -all lists set" "$(cd "$work" && "$ztk" doc -all 2>/dev/null | grep -cx set)" "1"
exit $fail
