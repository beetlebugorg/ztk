#!/bin/sh
# Puts fingers on the touch screen of a private Xorg server and checks the
# events of ztk: each finger, the pinch, and one press for one tap. The server
# has the drivers "dummy" and "inputtest", so it needs no screen and no device.
# Use: tests/x11-touch.sh [ztk program]
# Exit status: 0 passed, 1 failed, 77 when a tool is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
mods=/usr/lib/xorg/modules
for tool in Xorg python3; do
    command -v "$tool" >/dev/null 2>&1 || { echo "SKIP: $tool is not on the path"; exit 77; }
done
for m in input/inputtest_drv.so drivers/dummy_drv.so; do
    [ -f "$mods/$m" ] || { echo "SKIP: Xorg has no $m"; exit 77; }
done
[ "$(id -u)" = 0 ] || { echo "SKIP: Xorg reads this configuration only as root"; exit 77; }
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
tmp="$(mktemp -d /tmp/ztktouch.XXXX)"
cat >"$tmp/xorg.conf" <<EOF
Section "ServerFlags"
    Option "AutoAddDevices" "false"
    Option "AutoEnableDevices" "false"
EndSection
Section "Device"
    Identifier "card"
    Driver "dummy"
    VideoRam 32768
EndSection
Section "Monitor"
    Identifier "monitor"
    HorizSync 5-1000
    VertRefresh 5-200
EndSection
Section "Screen"
    Identifier "screen"
    Device "card"
    Monitor "monitor"
    DefaultDepth 24
    SubSection "Display"
        Depth 24
        Modes "800x600"
        Virtual 800 600
    EndSubSection
EndSection
Section "InputDevice"
    Identifier "finger"
    Driver "inputtest"
    Option "SocketPath" "$tmp/finger"
    Option "DeviceType" "Touch"
    Option "TouchCount" "5"
EndSection
Section "ServerLayout"
    Identifier "layout"
    Screen "screen"
    InputDevice "finger" "SendCoreEvents"
EndSection
EOF
n=90
while [ -e "/tmp/.X11-unix/X$n" ] || [ -e "/tmp/.X$n-lock" ]; do n=$((n + 1)); done
Xorg ":$n" -config "$tmp/xorg.conf" -logfile "$tmp/xorg.log" -nolisten tcp -noreset -novtswitch -sharevts >"$tmp/xorg.out" 2>&1 &
xpid=$!
zpid=""
cleanup() {
    [ -n "$zpid" ] && kill "$zpid" 2>/dev/null
    kill "$xpid" 2>/dev/null
    wait "$xpid" 2>/dev/null
    rm -rf "$tmp"
}
trap cleanup EXIT
k=0
while { [ ! -S "/tmp/.X11-unix/X$n" ] || [ ! -S "$tmp/finger" ]; } && [ "$k" -lt 100 ]; do sleep 0.1; k=$((k + 1)); done
[ -S "$tmp/finger" ] || { echo "FAIL: Xorg did not start"; tail -20 "$tmp/xorg.log" "$tmp/xorg.out"; exit 1; }
env -u WAYLAND_DISPLAY DISPLAY=":$n" XAUTHORITY="$tmp/none" timeout 40 "$ztk" "$root/tests/scripts/x11-touch.tcl" "$tmp/stop" >"$tmp/out" 2>"$tmp/err" &
zpid=$!
k=0
while ! grep -q ready "$tmp/out" && [ "$k" -lt 100 ]; do sleep 0.1; k=$((k + 1)); done
python3 "$root/tests/x11/touch.py" "$tmp/finger" 800 600 \
    down:0:100:100 up:0:100:100 wait:0.2 \
    down:1:200:200 down:2:300:200 move:2:400:200 up:1:200:200 up:2:400:200 || { echo "FAIL: no fingers"; exit 1; }
sleep 0.5
touch "$tmp/stop"
wait "$zpid"
zpid=""
grep -v '^ready' "$tmp/out" | grep -v '^PinchMoved' >"$tmp/got"
# The first finger gives a press at once, because the frame has no button 3.
cat >"$tmp/want" <<'EOF'
TouchBegan 0 100 100
press 100 100
TouchEnded 0 100 100
release 100 100
TouchBegan 0 200 200
press 200 200
TouchBegan 1 300 200
PinchBegan 1.000 250 200
TouchMoved 1 400 200
TouchEnded 0 200 200
PinchEnded 2.000 300 200
release 200 200
TouchEnded 1 400 200
EOF
fail=0
diff "$tmp/want" "$tmp/got" || { echo "FAIL: other events (<: wanted, >: got)"; fail=1; }
grep -v '^frames:' "$tmp/err" | grep . && { echo "FAIL: stderr above"; fail=1; }
[ "$fail" -eq 0 ] && echo "PASS: the X11 client: the fingers of a touch screen"
exit "$fail"
