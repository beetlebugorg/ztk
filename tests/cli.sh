#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the command line of the ztk program on the headless backend.
# Use: tests/cli.sh      (after: zig build)
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="$root/zig-out/bin/ztk"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
cap="systemd-run --user --scope -q -p MemoryMax=2G -p MemorySwapMax=0 --"
# A container often has no user session of systemd, and systemd-run
# fails there with no run of ztk. The checks then run with no cap.
if ! $cap true >/dev/null 2>&1; then
    echo "note: systemd-run --user does not run here, so the checks run with no memory cap"
    cap=
fi
# The real path: on macOS the temp folder is under /var, a link to
# /private/var, and a search of the PATH gives the real path.
work="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$work"' EXIT
fail=0
check() {
    if [ "$2" = "$3" ]; then echo "ok: $1"; else echo "FAIL: $1 (got '$2', want '$3')"; fail=1; fi
}
# The first word after ztk is the version of build.zig.zon.
want_version="$(sed -n 's/^ *\.version = "\(.*\)",$/\1/p' "$root/build.zig.zon")"
check "version" "$($cap "$ztk" --version | cut -d' ' -f1-2)" "ztk $want_version"
$cap "$ztk" --headless --exit-after-frames 1 --screenshot "$work/smoke.png" "$root/tests/scripts/smoke.tcl" >/dev/null 2>&1
check "screenshot equals the golden file" "$(cmp "$work/smoke.png" "$root/tests/golden/smoke.png" && echo same)" "same"
printf 'label .l -text hi; pack .l; update; exit 0\n' >"$work/exit.tcl"
$cap timeout 20 "$ztk" --headless --screenshot "$work/exit.png" "$work/exit.tcl" >/dev/null 2>&1; code=$?
check "screenshot at exit: status" "$code" "0"
check "screenshot at exit: file" "$([ -s "$work/exit.png" ] && echo yes)" "yes"
printf 'label .l -text hi; pack .l; after 10 {exit 3}\n' >"$work/exit3.tcl"
$cap timeout 20 "$ztk" --headless --screenshot "$work/exit3.png" "$work/exit3.tcl" >/dev/null 2>&1; code=$?
check "screenshot at exit in a timer: status" "$code" "3"
check "screenshot at exit in a timer: file" "$([ -s "$work/exit3.png" ] && echo yes)" "yes"
printf 'label .l -text hi; pack .l; update\n' >"$work/noexit.tcl"
$cap timeout 20 "$ztk" --headless --screenshot "$work/noexit.png" "$work/noexit.tcl" >/dev/null 2>&1
check "screenshot at exit: the same picture" "$(cmp "$work/exit.png" "$work/noexit.png" && echo same)" "same"
out="$($cap "$ztk" --headless --exit-after-frames 5 "$root/tests/scripts/smoke.tcl" 2>&1)"
check "five frames" "$out" "frames: 5"
printf 'entry .e; pack .e; focus .e\n' >"$work/focus.tcl"
out="$($cap timeout 20 "$ztk" --headless "$work/focus.tcl" 2>&1)"; code=$?
check "a focused entry ends the headless run: status" "$code" "0"
check "a focused entry ends the headless run: frames" "$out" "frames: 2"
# Only Linux and the BSDs need a Wayland or X display. On macOS and
# Windows ztk opens a window, and the run waits for it to close. The
# timeout ends a run that opens a window all the same.
case "$(uname)" in Darwin|MINGW*|MSYS*|CYGWIN*) ;; *)
    out="$(env -u WAYLAND_DISPLAY -u DISPLAY $cap timeout 20 "$ztk" "$root/tests/scripts/smoke.tcl" 2>&1)"
    check "no display" "$out" "ztk: no Wayland or X display. Use --headless or ZTK_HEADLESS=1, or run in a desktop session."
;; esac
out="$($cap "$ztk" --headless nosuch.tcl 2>&1)"; code=$?
check "missing file status" "$code" "1"
case "$out" in *nosuch.tcl*) echo "ok: the message names the file" ;; *) echo "FAIL: the message does not name the file: $out"; fail=1 ;; esac
echo 'puts [' >"$work/bad.tcl"
out="$($cap "$ztk" --headless "$work/bad.tcl" 2>&1)"; code=$?
check "syntax error status" "$code" "1"
case "$out" in *close-bracket*) echo "ok: the syntax error is printed" ;; *) echo "FAIL: no syntax error: $out"; fail=1 ;; esac
out="$(ZTK_FRAME_STATS=1 $cap "$ztk" --headless --exit-after-frames 3 "$root/tests/scripts/smoke.tcl" 2>&1)"
case "$out" in *"frames: 3"*"paint: count 3"*) echo "ok: the frame statistics" ;; *) echo "FAIL: no statistics: $out"; fail=1 ;; esac
printf 'label .l; pack .l\nproc tick {} { .l configure -text [incr ::n]; after 50 tick }\ntick\n' >"$work/term.tcl"
out="$(ZTK_FRAME_STATS=1 $cap timeout -s TERM 2 "$ztk" --headless "$work/term.tcl" 2>&1)"
case "$out" in *"paint: count"*) echo "ok: the frame statistics after a SIGTERM" ;; *) echo "FAIL: no statistics after a SIGTERM: $out"; fail=1 ;; esac
# A script file has the line ends of `source`: CR LF and a CR alone are a
# newline, so a backslash at the end of a line goes on in the next one, and
# the ^Z character ends the script. A byte order mark at the start is no
# part of it.
printf 'set a [list x \\\r\n    y]\r\nputs [llength $a]\r\n' >"$work/crlf.tcl"
check "a script with CR LF goes on after a backslash" "$($cap "$ztk" --headless "$work/crlf.tcl" 2>/dev/null)" "2"
printf 'puts a\rputs b\n' >"$work/cr.tcl"
check "a CR alone ends a line" "$($cap "$ztk" --headless "$work/cr.tcl" 2>/dev/null | tr '\n' ' ')" "a b "
printf 'puts one\n\032puts two\n' >"$work/eof.tcl"
out="$($cap "$ztk" --headless "$work/eof.tcl" 2>/dev/null)"; code=$?
check "the ^Z character ends a script" "$out $code" "one 0"
printf '\357\273\277puts bom\n' >"$work/bom.tcl"
check "a byte order mark is no command" "$($cap "$ztk" --headless "$work/bom.tcl" 2>/dev/null)" "bom"
echo 'exit 3' >"$work/exit.tcl"
$cap "$ztk" --headless "$work/exit.tcl" >/dev/null 2>&1; check "exit status" "$?" "3"
printf 'set f [open out.txt w]; puts $f hi; close $f; set f [open out.txt]; puts [read -nonewline $f]; close $f\n' >"$work/f.tcl"
mkdir -p "$work/cwd"
check "a file in the current folder" "$(cd "$work/cwd" && $cap "$ztk" --headless "$work/f.tcl" 2>/dev/null)" "hi"
check "the file is in the current folder" "$(test -f "$work/cwd/out.txt" && echo yes)" "yes"
printf 'set f [open {%s/abs.txt} w]; puts $f hi; close $f; puts [file exists {%s/abs.txt}]\n' "$work" "$work" >"$work/abs.tcl"
check "an absolute path of the host" "$($cap "$ztk" --headless "$work/abs.tcl" 2>/dev/null)" "1"
mkdir -p "$work/root"
$cap "$ztk" --headless --root "$work/root" "$work/f.tcl" >/dev/null 2>&1
check "the file goes in the root" "$(test -f "$work/root/out.txt" && echo yes)" "yes"
out="$($cap "$ztk" --headless --allow nonsense "$work/f.tcl" 2>&1)"
check "an unknown capability" "$(printf '%s\n' "$out" | head -1)" 'ztk: unknown capability "nonsense"'
out="$($cap "$ztk" --headless --allow hotkey,file,chanels "$work/f.tcl" 2>&1)"
check "a mistyped capability in a list" "$(printf '%s\n' "$out" | head -1)" 'ztk: unknown capability "chanels": did you mean channels?'
printf 'puts [llength [info commands exec]]\n' >"$work/exec.tcl"
check "exec needs --allow" "$($cap "$ztk" --headless "$work/exec.tcl" 2>/dev/null)" "0"
printf 'puts done\n' >"$work/part.tcl"
printf 'puts [list [info commands file] [info commands open]]; source {%s/part.tcl}\n' "$work" >"$work/src.tcl"
check "file, open, and source in --headless (#143)" "$($cap "$ztk" --headless "$work/src.tcl" 2>/dev/null)" "$(printf 'file open\ndone')"
printf 'ttk::progressbar .busy -mode indeterminate\npack .busy\n.busy start\n' >"$work/busy.tcl"
perl -e 'alarm 20; exec @ARGV' $cap "$ztk" --headless --exit-after-frames 2 "$work/busy.tcl" >/dev/null 2>&1
check "an indeterminate progressbar ends at --exit-after-frames (#142)" "$?" "0"
printf 'wm geometry . 100x40\nlabel .l -text idle\npack .l\nproc tick {} { after 30000 tick }\ntick\n' >"$work/tick.tcl"
perl -e 'alarm 20; exec @ARGV' $cap "$ztk" --headless --exit-after-frames 3 "$work/tick.tcl" >/dev/null 2>&1
check "a timer that sets itself again ends at --exit-after-frames (ztk#2258)" "$?" "0"
# Plain --headless follows the real clock: 2 s of a timer of 50 ms that
# sets itself again use little CPU time; the virtual clock used a full CPU
# (ztk#2258).
printf 'proc tick {} { after 50 tick }\ntick\n' >"$work/idle.tcl"
cpu="$(python3 -I -c '
import resource, subprocess, sys
try: subprocess.run(sys.argv[1:], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=2)
except subprocess.TimeoutExpired: pass
r = resource.getrusage(resource.RUSAGE_CHILDREN)
print(int((r.ru_utime + r.ru_stime) * 1000))' "$ztk" --headless "$work/idle.tcl")"
if [ "$cpu" -lt 1000 ]; then echo "ok: a headless timer sleeps: $cpu ms of CPU in 2 s (ztk#2258)"; else echo "FAIL: a headless timer used $cpu ms of CPU in 2 s (ztk#2258)"; fail=1; fi
printf 'puts stderr E\nputs O\n' >"$work/stderr.tcl"
check "puts stdout goes to stdout (#750)" "$($cap "$ztk" --headless "$work/stderr.tcl" 2>/dev/null)" "O"
case "$($cap "$ztk" --headless "$work/stderr.tcl" 2>&1 >/dev/null)" in E*) echo "ok: puts stderr goes to stderr (#750)" ;; *) echo "FAIL: puts stderr is not on stderr"; fail=1 ;; esac
printf 'set ts {}\nfor {set i 0} {$i < 10} {incr i} {lappend ts [thread::create]}\nputs [llength $ts]\nputs [catch {thread::create} m]\nputs $m\nexit\n' >"$work/threads.tcl"
check "--threads 10: ten threads start, the 11th names the flag (#791)" "$($cap "$ztk" --headless --allow thread --threads 10 "$work/threads.tcl" 2>&1)" "$(printf '10\n1\ntoo many threads at the level interp: the limit is 10 (flag --threads)')"
check "--threads with no number (#791)" "$($cap "$ztk" --headless --threads x "$work/threads.tcl" 2>&1)" 'ztk: --threads needs a number: "x"'
printf 'puts "[tk touchscreen] [winfo screenwidth .]x[winfo screenheight .]"\nupdate\nputs [winfo width .]x[winfo height .]\n' >"$work/phone.tcl"
check "--touch --size: a touch screen and a window of 390x844 (#898)" "$($cap "$ztk" --headless --touch --size 390x844 "$work/phone.tcl" 2>/dev/null)" "$(printf '1 390x844\n390x844')"
check "no --touch: no touch screen (#898)" "$($cap "$ztk" --headless "$work/phone.tcl" 2>/dev/null | head -1)" "0 1920x1080"
check "--size with a bad value (#898)" "$($cap "$ztk" --headless --size 0x844 "$work/phone.tcl" 2>&1)" 'ztk: bad size "0x844": the size is WIDTHxHEIGHT, each from 1 to 16384'
# 1,000 synchronous sends from a thread to the main thread, which waits in
# vwait with no timer: each send wakes the loop (#827). With the poll of
# 5 ms of before, they took more than 5 s.
printf 'package require Thread\nset main [thread::id]\nset t0 [clock milliseconds]\nthread::create [list apply {{m} {for {set i 0} {$i < 1000} {incr i} {thread::send $m {incr ::n}}; thread::send -async $m {set ::done 1}}} $main]\nset n 0\nvwait ::done\nset ms [expr {[clock milliseconds] - $t0}]\nputs [list $n [expr {$ms < 3000 ? "fast" : "slow $ms ms"}]]\nexit\n' >"$work/sends.tcl"
check "1000 sends of a thread wake the loop each time (#827)" "$($cap "$ztk" --headless --allow thread,clock "$work/sends.tcl" 2>&1)" "1000 fast"
printf 'puts [tk appdata]\n' >"$work/notes.tcl"
# macOS has the folder of the system, and no XDG_DATA_HOME.
if [ "$(uname)" = Darwin ]; then
    check "tk appdata on macOS (#905)" "$(env HOME=/h XDG_DATA_HOME=/d $cap "$ztk" --headless "$work/notes.tcl" 2>/dev/null)" "/h/Library/Application Support/notes"
else
    check "tk appdata on a desktop (#905)" "$(env HOME=/h XDG_DATA_HOME= $cap "$ztk" --headless "$work/notes.tcl" 2>/dev/null)" "/h/.local/share/notes"
    check "tk appdata with XDG_DATA_HOME (#905)" "$(env HOME=/h XDG_DATA_HOME=/d $cap "$ztk" --headless "$work/notes.tcl" 2>/dev/null)" "/d/notes"
fi
# The program gives ztcl the random bytes of the system (ztk#2551).
printf 'package require ztcl::crypto; puts [string length [ztcl::crypto random 32]]; exit\n' >"$work/random.tcl"
check "ztcl::crypto random needs --allow random, and works with it" "$($cap "$ztk" --headless --allow random "$work/random.tcl" 2>&1)" "32"
# exec and auto_execok search the PATH of the process with --allow exec
# alone, as in the ztcl program: exec includes env.
mkdir -p "$work/bin"
printf '#!/bin/sh\necho found\n' >"$work/bin/ztk-path-prog"
chmod +x "$work/bin/ztk-path-prog"
printf 'puts "[exec ztk-path-prog] [auto_execok ztk-path-prog] [info exists env(PATH)]"\n' >"$work/path.tcl"
check "exec and auto_execok search the PATH with --allow exec" "$(env PATH="$work/bin:$PATH" $cap "$ztk" --headless --allow exec "$work/path.tcl" 2>/dev/null | head -1)" "found $work/bin/ztk-path-prog 1"
# Host mode gives the real values of tcl_platform, as wish does, and
# --root keeps the fixed values of the sandbox.
printf 'puts "$tcl_platform(os) [expr {$tcl_platform(machine) ne "generic"}]"\nexit\n' >"$work/plat.tcl"
check "host mode gives the real tcl_platform" "$($cap "$ztk" --headless "$work/plat.tcl" 2>/dev/null | head -1)" "$(uname -s) 1"
mkdir -p "$work/proot"; cp "$work/plat.tcl" "$work/proot/plat.tcl"
check "--root keeps the fixed tcl_platform" "$($cap "$ztk" --headless --root "$work/proot" "$work/proot/plat.tcl" 2>/dev/null | head -1)" "ztcl 0"
# -encoding NAME FILE with --allow reads the script in NAME, as in
# Tk_MainEx (main-2.1 of main.test of Tk 8.6.16, #2420): --allow sets the
# capabilities after the command of the script is made.
printf 'puts [string equal \342\202\254 \342\202\254]\nexit\n' >"$work/enc.tcl"
check "-encoding utf-8 with --allow reads the script" "$($cap "$ztk" --headless --allow package -encoding utf-8 "$work/enc.tcl" 2>&1 | head -1)" "1"
# A runtime of another build beside the program must not get into an app.
sh "$(dirname "$0")/bundle-runtime-version.sh" "$ztk"
case $? in 0 | 77) ;; *) fail=1 ;; esac
exit "$fail"
