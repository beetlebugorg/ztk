#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Bundles a script into one program file and runs it with ZTK_HEADLESS=1
# and no display. The script prints its arguments and the size of its
# window, so the run checks that each word goes to the script and that
# the headless backend runs it. A second app checks the limit flag of
# threads of the bundle. A bundle into a folder that does not exist
# makes the folder (ztk#1024).
# Use: tests/bundle-headless.sh [ztk]
set -eu
ztk="${1:-zig-out/bin/ztk}"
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
case "$("$ztk" bundle --help 2>&1)" in *--desktop*)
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
