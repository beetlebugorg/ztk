#!/bin/sh
# Shows the icon of `tk systray` with ztk on a private Xvfb and a private
# session bus. gdbus reads the icon as a panel does, and calls Activate
# and ContextMenu. dbus-monitor sees the call to the watcher. The bus has
# no service for notifications, and `tk sysnotify` gives no error then.
# Use: tests/systray-x11.sh [ztk program]
# Exit status: 0 passed, 1 failed, 77 when a tool is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
for tool in Xvfb dbus-run-session gdbus dbus-monitor; do
    command -v "$tool" >/dev/null 2>&1 || { echo "SKIP: $tool is not on the path"; exit 77; }
done
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
# A private bus with no services to start.
if [ -z "${ZTK_TRAY_INNER:-}" ]; then
    rt="$(mktemp -d /tmp/ztkrt.XXXX)"
    chmod 700 "$rt"
    mkdir "$rt/services"
    cat >"$rt/bus.conf" <<CONF
<busconfig>
  <type>session</type>
  <listen>unix:path=$rt/bus</listen>
  <auth>EXTERNAL</auth>
  <servicedir>$rt/services</servicedir>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
CONF
    env -u WAYLAND_DISPLAY -u DISPLAY ZTK_TRAY_INNER="$rt" \
        dbus-run-session --config-file="$rt/bus.conf" -- sh "$0" "$ztk"
    status=$?
    rm -rf "$rt"
    exit "$status"
fi
rt="$ZTK_TRAY_INNER"
Xvfb -displayfd 3 -screen 0 800x600x24 -nolisten tcp 3>"$rt/display" 2>"$rt/xvfb.log" &
pid=$!
mpid=""
zpid=""
cleanup() {
    [ -n "$zpid" ] && kill "$zpid" 2>/dev/null
    [ -n "$mpid" ] && kill "$mpid" 2>/dev/null
    kill "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
}
trap cleanup EXIT
n=0
while [ ! -s "$rt/display" ] && [ "$n" -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
[ -s "$rt/display" ] || { echo "FAIL: Xvfb has no display"; exit 1; }
DISPLAY=":$(cat "$rt/display")"
export DISPLAY
dbus-monitor --session "interface='org.kde.StatusNotifierWatcher'" >"$rt/mon" 2>&1 &
mpid=$!
sleep 0.3
cat >"$rt/app.tcl" <<'TCL'
wm title . Backup
image create photo dot -width 4 -height 4
dot put #ff8040 -to 0 0 4 4
tk systray create -image dot -text first -button1 {puts "button 1"} -button3 {
    puts "button 3"
    tk systray destroy
    puts "exists [tk systray exists]"
    after 300 exit
}
tk systray configure -text "second tip"
tk sysnotify "The backup" "It is done."
puts ready
after 10000 {puts "no click came"; exit 1}
TCL
"$ztk" --allow notify "$rt/app.tcl" >"$rt/out" 2>"$rt/err" &
zpid=$!
name="org.kde.StatusNotifierItem-$zpid-1"
item=/StatusNotifierItem
iface=org.kde.StatusNotifierItem
prop() { gdbus call --session -d "$name" -o "$item" -m org.freedesktop.DBus.Properties.Get "$iface" "$1" 2>&1; }
n=0
while ! prop Title | grep -q 'second tip' && [ "$n" -lt 60 ]; do sleep 0.1; n=$((n + 1)); done
echo "Title $(prop Title)" >"$rt/props"
echo "IconPixmap $(prop IconPixmap | cut -c1-60)" >>"$rt/props"
for m in Activate ContextMenu; do
    gdbus call --session -d "$name" -o "$item" -m "$iface.$m" 10 20 >/dev/null 2>&1 || echo "FAIL: the call of $m"
done
wait "$zpid" 2>/dev/null
zpid=""
sleep 0.2
cat "$rt/props" "$rt/out"
fail=0
check() { grep -q "$2" "$rt/$1" || { echo "FAIL: $1 has no line with: $2"; fail=1; }; }
check props "^Title .*'second tip'"
check props '^IconPixmap (<\[(4, 4, '
check out '^button 1$'
check out '^button 3$'
check out '^exists 0$'
check mon 'RegisterStatusNotifierItem'
grep -v "CPU renderer" "$rt/err"
[ "$fail" -eq 0 ] && echo "PASS: tk systray on X11"
exit "$fail"
