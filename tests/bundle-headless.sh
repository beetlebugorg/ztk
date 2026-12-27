#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Bundles a script into one program file and runs it with ZTK_HEADLESS=1
# and no display. The script prints its arguments and the size of its
# window, so the run checks that each word goes to the script and that
# the headless backend runs it. A second app checks the limit flag of
# threads of the bundle. A bundle into a folder that does not exist
# makes the folder (ztk#1024). The words run and test go to the script of
# a bundled app, in one program file and in the layout of a macOS app,
# and the app reads no ztcl.project of the current folder (ztk#1921).
# The flag --test-commands is a word of the script of a bundled app, so
# the app has no test command of Tk (ztk#1851).
# Use: tests/bundle-headless.sh [ztk]
set -eu
ztk="${1:-zig-out/bin/ztk}"
# Some steps change the folder, so the path has to be whole.
case "$ztk" in
    /* | [A-Za-z]:*) ;;
    *) ztk="$PWD/$ztk" ;;
esac
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
cat > "$dir/app.tcl" <<'TCL'
label .l -text hi -width 10
pack .l
update
puts "args=$argv"
puts "w=[expr {[winfo width .] > 0}]"
exit
TCL
"$ztk" bundle -o "$dir/app" "$dir/app.tcl" 2>/dev/null
out="$(env -u WAYLAND_DISPLAY -u DISPLAY ZTK_HEADLESS=1 timeout 60 "$dir/app" --headless x | tr -d '\r')"
want="args=--headless x
w=1"
if [ "$out" != "$want" ]; then
    printf 'bundle-headless: got:\n%s\nwant:\n%s\n' "$out" "$want" >&2
    exit 1
fi
cat > "$dir/tc.tcl" <<'TCL'
puts "args=$argv testembed=[llength [info commands testembed]]"
exit
TCL
"$ztk" bundle -o "$dir/tc" "$dir/tc.tcl" 2>/dev/null
out="$(env -u WAYLAND_DISPLAY -u DISPLAY ZTK_HEADLESS=1 timeout 60 "$dir/tc" --test-commands | tr -d '\r')"
if [ "$out" != "args=--test-commands testembed=0" ]; then
    printf 'bundle-headless: --test-commands in a bundled app: got:\n%s\n' "$out" >&2
    exit 1
fi
# run and test are words of the script, in a folder with a project.
mkdir "$dir/proj"
printf 'format 1\nkind app\nname p\nversion 0.1.0\nmain nope.tcl\n' > "$dir/proj/ztcl.project"
for word in run test; do
    out="$(cd "$dir/proj" && env -u WAYLAND_DISPLAY -u DISPLAY ZTK_HEADLESS=1 timeout 60 "$dir/app" $word x | tr -d '\r')"
    if [ "$out" != "args=$word x
w=1" ]; then
        printf 'bundle-headless: app %s: got:\n%s\n' "$word" "$out" >&2
        exit 1
    fi
done
# The layout of a macOS app: Name.app/Contents/MacOS/PROGRAM with
# Resources/ztk.conf and Resources/app/.
mac="$dir/A.app/Contents"
mkdir -p "$mac/MacOS" "$mac/Resources/app"
cp "$ztk" "$mac/MacOS/a"
cp "$dir/app.tcl" "$mac/Resources/app/main.tcl"
printf 'main=main.tcl\n' > "$mac/Resources/ztk.conf"
for word in run test bundle; do
    out="$(cd "$dir/proj" && env -u WAYLAND_DISPLAY -u DISPLAY ZTK_HEADLESS=1 timeout 60 "$mac/MacOS/a" $word x | tr -d '\r')"
    if [ "$out" != "args=$word x
w=1" ]; then
        printf 'bundle-headless: A.app %s: got:\n%s\n' "$word" "$out" >&2
        exit 1
    fi
done
# The key exec_env of the project: a program of exec gets the variables
# of the list and no other, in a program file, in an app folder, and with
# ztk run (ztk#2477). Without the key it gets each variable.
mkdir "$dir/ee"
cat > "$dir/ee/main.tcl" <<'TCL'
set names {}
foreach line [split [exec /usr/bin/env] \n] {
    set name [lindex [split $line =] 0]
    if {$name in {PATH ZTK_KEPT ZTK_SECRET}} { lappend names $name }
}
puts [lsort $names]
exit
TCL
child_env() {
    env -u WAYLAND_DISPLAY -u DISPLAY ZTK_HEADLESS=1 ZTK_KEPT=1 ZTK_SECRET=1 timeout 60 "$@" | tr -d '\r'
}
for key in 'exec_env {PATH ZTK_KEPT}' 'exec_env {}' ''; do
    case "$key" in *KEPT*) want='PATH ZTK_KEPT' ;; '') want='PATH ZTK_KEPT ZTK_SECRET' ;; *) want='' ;; esac
    printf 'format 1\nkind app\nname ee\nversion 0.1.0\nmain main.tcl\nallow exec\n%s\n' "$key" > "$dir/ee/ztcl.project"
    (cd "$dir/ee" && "$ztk" bundle -o "$dir/eeapp" 2>/dev/null)
    cp "$dir/ee/main.tcl" "$mac/Resources/app/main.tcl"
    printf 'main=main.tcl\nallow=exec\n' > "$mac/Resources/ztk.conf"
    case "$key" in *KEPT*) echo 'exec_env=PATH ZTK_KEPT' ;; '') ;; *) echo 'exec_env=' ;; esac >> "$mac/Resources/ztk.conf"
    for how in file folder run; do
        case $how in
            file) out="$(child_env "$dir/eeapp")" ;;
            folder) out="$(child_env "$mac/MacOS/a")" ;;
            run) out="$(cd "$dir/ee" && child_env "$ztk" run --allow exec)" ;;
        esac
        if [ "$out" != "$want" ]; then
            printf 'bundle-headless: %s with "%s": a child got "%s", want "%s"\n' "$how" "$key" "$out" "$want" >&2
            exit 1
        fi
    done
done
# --threads goes to the program: with --threads 10, ten threads start
# and the 11th fails with the name of the flag (ztk#791).
cat > "$dir/threads.tcl" <<'TCL'
set n 0
for {set i 1} {$i <= 11} {incr i} {
    if {[catch {thread::create {thread::wait}} m]} { puts "fail $i: $m"; break }
    incr n
}
puts started=$n
exit
TCL
"$ztk" bundle -o "$dir/threads" --allow thread,channels --threads 10 "$dir/threads.tcl" 2>/dev/null
out="$(env -u WAYLAND_DISPLAY -u DISPLAY ZTK_HEADLESS=1 timeout 60 "$dir/threads" | tr -d '\r')"
want="fail 11: too many threads at the level interp: the limit is 10 (flag --threads)
started=10"
if [ "$out" != "$want" ]; then
    printf 'bundle-headless: --threads 10: got:\n%s\nwant:\n%s\n' "$out" "$want" >&2
    exit 1
fi
# --desktop writes the desktop entry with the name of the program file.
# It is for a Linux target, and the target is this host: the help names
# the flag on each system, so the check asks for the system (ztk#681).
case "$(uname -s)" in Linux)
    "$ztk" bundle -o "$dir/notes" --desktop --name "My Notes" "$dir/app.tcl" 2>/dev/null
    grep -qx 'Exec=notes' "$dir/notes.desktop" && grep -qx 'Name=My Notes' "$dir/notes.desktop" || {
        echo "bundle-headless: notes.desktop is missing or wrong" >&2
        exit 1
    }
    ;;
esac
# -o in a folder that does not exist: ztk makes it. A folder that is a
# file gives an error that names it.
"$ztk" bundle -o "$dir/new/sub/app" "$dir/app.tcl" 2>/dev/null
[ -x "$dir/new/sub/app" ] || { echo "bundle-headless: no program in the new folder new/sub" >&2; exit 1; }
if msg="$("$ztk" bundle -o "$dir/app.tcl/app" "$dir/app.tcl" 2>&1)"; then
    echo "bundle-headless: -o under a file did not fail" >&2
    exit 1
fi
case "$msg" in *"cannot make the folder $dir/app.tcl of $dir/app.tcl/app"*) ;; *)
    printf 'bundle-headless: -o under a file: got:\n%s\n' "$msg" >&2
    exit 1
    ;;
esac
echo "bundle-headless: ok"
