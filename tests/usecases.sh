#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs the examples of the use-case pages (examples/usecases/) in
# ztk --headless and checks their output: the plugin host, the log
# dashboard with a fixed log and a live log with a rotation, and the CSV
# window with a drop. The plugin host needs the isolation level process;
# on a host without it, that part prints SKIP.
# With the argument `shots`, it also writes the pictures of the pages,
# usecase-*.png, into docs/site/shots. With ZTK_WASM_DEMOS set to a clone
# of ztk-wasm-demos, it also draws dist/rust-sheet.wasm.
# Use: tests/usecases.sh [shots]      (after: zig build)
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="$root/zig-out/bin/ztk"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
shots=""
[ "${1:-}" = shots ] && shots="$root/docs/site/shots"
cap=""
command -v systemd-run >/dev/null 2>&1 && cap="systemd-run --user --scope -q -p MemoryMax=4G -p MemorySwapMax=0 --"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
fail=0
check() {
    if eval "$2"; then echo "ok: $1"; else echo "FAIL: $1"; fail=1; fi
}
# shot NAME SCHEMES DIR SCRIPT ARGS...: a picture at scale 2 for each
# scheme. With the scheme `one`, the file is NAME.png in light.
shot() {
    name=$1 schemes=$2 dir=$3
    shift 3
    [ -n "$shots" ] || return 0
    for scheme in $schemes; do
        flag="" file="$shots/$name-$scheme.png"
        [ "$scheme" = dark ] && flag="--dark"
        [ "$scheme" = one ] && file="$shots/$name.png"
        (cd "$dir" && ZTK_NO_ANIMATION=1 timeout 120 $cap "$ztk" --headless $flag --scale 2 --screenshot "$file" "$@" >/dev/null 2>&1)
        [ -s "$file" ] && echo "wrote $file" || { echo "FAIL: no picture $file"; fail=1; }
    done
}

# ---- the plugin host ----
# The folder of the host is its root folder. secret.txt is outside it, and
# escape.txt is a symbolic link to secret.txt.
mkdir -p "$work/ph"
cp -R "$root/examples/usecases/plugin-host" "$work/ph/"
echo "TOP SECRET: a plugin must not read this file." >"$work/ph/secret.txt"
ln -s ../secret.txt "$work/ph/plugin-host/escape.txt"
printf 'set t [thread::create -isolation process {thread::wait}]\nputs [thread::send $t {expr {6*7}}]\nexit 0\n' >"$work/probe.tcl"
if [ "$($cap "$ztk" --headless --allow thread --root "$work" "$work/probe.tcl" 2>/dev/null)" != 42 ]; then
    echo "SKIP: plugin host: this host has no isolation level process"
else
    ph="$work/ph/plugin-host"
    out=$(cd "$ph" && timeout 120 $cap "$ztk" --headless --allow thread,meter,event --root . app.tcl -demo 2>&1)
    for want in "title-case ok" "word-stats ok" "spin compute" "hog memory" "snoop blocked" "phone-home blocked"; do
        check "plugin host: $want" 'echo "$out" | grep -q "^event: $want "'
    done
    check "plugin host: title-case gives title case" 'echo "$out" | grep -q "^event: title-case ok units=[0-9]* The Quick Brown Fox"'
    check "plugin host: spin stops at its compute limit" 'echo "$out" | grep -q "^event: spin compute units=20000000 "'
    check "plugin host: snoop reads notes.txt in its folder" 'echo "$out" | grep "^event: snoop" | grep -q "notes.txt: READ 46 bytes"'
    check "plugin host: snoop reads no file outside its folder" '! echo "$out" | grep "^event: snoop" | grep -q -e "secret.txt: READ" -e "escape.txt: READ" -e "passwd: READ" -e "shadow: READ"'
    check "plugin host: phone-home has no socket command" 'echo "$out" | grep "^event: phone-home" | grep -q "invalid command name \"socket\""'
    shot usecase-plugin-host "light dark" "$ph" --allow thread,meter,event --root . app.tcl -demo
fi

# ---- the log dashboard ----
ld="$work/ld"
cp -R "$root/examples/usecases/log-dashboard" "$ld"
(cd "$ld" && $cap "$ztk" --headless --root . gen-log.tcl app.log -burst 2400 >/dev/null 2>&1)
check "log dashboard: the generator writes 2,400 lines" '[ "$(wc -l <"$ld/app.log")" -eq 2400 ]'
(cd "$ld" && $cap "$ztk" --headless --root . gen-log.tcl again.log -burst 2400 >/dev/null 2>&1)
check "log dashboard: the generator writes the same lines in each run" 'cmp -s "$ld/app.log" "$ld/again.log"'
a=$(cd "$ld" && timeout 60 $cap "$ztk" --headless --root . app.tcl app.log -shot 2>&1)
want="lines: ERROR=$(grep -c ' ERROR ' "$ld/app.log") WARN=$(grep -c ' WARN ' "$ld/app.log") INFO=$(grep -c ' INFO ' "$ld/app.log") DEBUG=$(grep -c ' DEBUG ' "$ld/app.log")"
check "log dashboard: the counts of each level match grep" 'echo "$a" | grep -qx "$want"'
check "log dashboard: 120 buckets of one second" 'echo "$a" | grep -qx "buckets: 120"'
check "log dashboard: the view keeps the last 400 lines" 'echo "$a" | grep -qx "shown: 400"'
b=$(cd "$ld" && timeout 60 $cap "$ztk" --headless --root . app.tcl app.log -shot -hide INFO,DEBUG,WARN -match 'api|db' 2>&1)
n=$(grep ' ERROR ' "$ld/app.log" | grep -cE 'api|db')
check "log dashboard: the filters show the $n ERROR lines of api or db" 'echo "$b" | grep -qx "shown: $n"'
# A live log: 100 lines, a rotation, then 100 lines in the new file.
(cd "$ld" && $cap "$ztk" --headless --root . gen-log.tcl part.log -burst 200 >/dev/null 2>&1)
head -n 100 "$ld/part.log" >"$ld/one.log"
tail -n 100 "$ld/part.log" >"$ld/two.log"
: >"$ld/live.log"
(cd "$ld" && timeout 60 "$ztk" --headless --root . app.tcl live.log -for 2500 >"$ld/live.out" 2>&1) &
dash=$!
(sleep 0.5; cat "$ld/one.log" >>"$ld/live.log"; sleep 0.7; : >"$ld/live.log"; cat "$ld/two.log" >>"$ld/live.log")
wait "$dash"
check "live log: the dashboard follows a rotation" 'grep -q "rotations: 1" "$ld/live.out"'
check "live log: the dashboard reads the lines of both files" 'grep -q "^read: 200 " "$ld/live.out"'
shot usecase-log-dashboard one "$ld" --root . app.tcl app.log -shot

# ---- the CSV window ----
cw="$root/examples/usecases/csv-window"
c=$(cd "$cw" && timeout 60 $cap "$ztk" --headless --root . csv-window.tcl -drop sample/bank.csv -shot 2>&1)
check "CSV window: a drop of bank.csv gives the summary" 'echo "$c" | grep -q "15 rows, 1 skipped. Income 7200.00, net 6484.56"'

# ---- ztk run: each example from its project file ----
# With no terminal, --allow gives the answer to the question of the
# capabilities of the project file.
r=$(cd "$root/examples/usecases/csv-window" && timeout 120 $cap "$ztk" run --allow clock,channels,file --headless --exit-after-frames 5 sample/bank.csv -shot 2>&1)
check "ztk run: the CSV window from its project file" 'echo "$r" | grep -q "15 rows, 1 skipped. Income 7200.00, net 6484.56"'
r=$(cd "$root/examples/usecases/log-dashboard" && timeout 120 $cap "$ztk" run --allow clock,channels,file --headless --exit-after-frames 5 "$ld/app.log" -shot 2>&1)
check "ztk run: the log dashboard from its project file" 'echo "$r" | grep -qx "buckets: 120"'
r=$(cd "$root/examples/usecases/csv-window" && "$ztk" run --allow thread --headless 2>&1)
check "ztk run: an --allow with no capability of the project still asks" 'echo "$r" | grep -q "requests the capabilities clock,channels,file"'
r=$(cd "$root/examples/usecases/csv-window" && "$ztk" bundle -o "$work/csv-app" 2>&1)
check "ztk bundle: the CSV window from its project file" '[ -x "$work/csv-app" ]'
r=$(cd "$root/examples/usecases/csv-window" && ZTK_HEADLESS=1 timeout 120 $cap "$work/csv-app" sample/bank.csv -shot 2>&1)
check "ztk bundle: the bundle of the project runs" 'echo "$r" | grep -q "15 rows, 1 skipped. Income 7200.00, net 6484.56"'
r=$(cd "$work" && "$ztk" run 2>&1)
check "ztk run: a folder with no project file is an error" 'echo "$r" | grep -q "no ztcl.project in this folder"'
# A file that the project file does not list is not in the payload.
mkdir -p "$work/proj"
printf 'format 1\nkind app\nname p\nversion 0.1.0\nmain main.tcl\nallow {}\n' >"$work/proj/ztcl.project"
printf 'puts [file exists [file join [file dirname [info script]] extra.tcl]]\nputs [catch {open /etc/hosts}]\nexit 0\n' >"$work/proj/main.tcl"
echo 'set x 1' >"$work/proj/extra.tcl"
r=$(cd "$work/proj" && "$ztk" run --headless 2>/dev/null)
check "ztk run: only the listed files, and no capability past allow" '[ "$r" = "$(printf "0\n1")" ]'
# The grants of ztk in the key allow (ztk#2386): with no terminal, the
# command line gives them; with no answer, the run stops.
mkdir -p "$work/grants" "$work/ghome"
printf 'format 1\nkind app\nname g\nversion 0.1.0\nmain main.tcl\nallow {event chromium}\n' >"$work/grants/ztcl.project"
printf 'puts [catch {ztk::webview .p -engine chromium}]\nexit 0\n' >"$work/grants/main.tcl"
r=$(cd "$work/grants" && HOME="$work/ghome" "$ztk" run --headless --allow event </dev/null 2>&1)
check "ztk run: the grants of ztk of allow need an answer" 'echo "$r" | grep -q "give them on the command line: --allow webview,chromium"'
r=$(cd "$work/grants" && HOME="$work/ghome" "$ztk" run --headless --allow event,chromium </dev/null 2>&1)
check "ztk run: --allow gives the grants of ztk of allow" '[ "$r" = "0" ]'
if command -v expect >/dev/null; then
    r=$(cd "$work/grants" && HOME="$work/ghome" expect -c "set timeout 60; spawn $ztk run --headless --allow event; expect {> }; send a\r; expect eof" 2>&1)
    check "ztk run: the answer always to the grants of ztk" 'echo "$r" | grep -qx "0.*"'
    r=$(cd "$work/grants" && HOME="$work/ghome" "$ztk" run --headless --allow event </dev/null 2>&1)
    check "ztk run: the stored answer gives the grants of ztk" '[ "$r" = "0" ]'
fi
shot usecase-csv-window one "$cw" --root . csv-window.tcl -drop sample/bank.csv -shot

# ---- the pictures of the other pages ----
if [ -n "$shots" ]; then
    # The check script of docs/agents.md, with no exit, after the click.
    { echo 'wm geometry . 320x140'
      sed '/^exit$/d' "$root/docs/agents.md" | awk '/^```tcl$/{f=1;next} /^```$/{if(f)exit} f'
    } >"$work/agent.tcl"
    shot usecase-agents "light dark" "$work" agent.tcl
    if [ -n "${ZTK_WASM_DEMOS:-}" ] && [ -f "$ZTK_WASM_DEMOS/dist/rust-sheet.wasm" ]; then
        cp "$ZTK_WASM_DEMOS/dist/rust-sheet.wasm" "$work/"
        echo 'ztk::wasm::run [file join [file dirname [info script]] rust-sheet.wasm]' >"$work/sheet.tcl"
        shot usecase-wasm-sheet one "$work" --exit-after-frames 3 sheet.tcl
    fi
fi
exit "$fail"
