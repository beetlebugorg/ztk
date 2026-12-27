#!/usr/bin/env python3
# Sends fingers to an Xorg server through its test driver "inputtest", as a
# touch screen of the size W x H does.
# Use: touch.py SOCKET W H STEP ...
#   down:ID:X:Y  move:ID:X:Y  up:ID:X:Y  wait:SECONDS
# A point is the middle of its pixel. The structs are of xf86-input-inputtest-protocol.h, on x86-64 and arm64.
import socket, struct, sys, time

path, w, h = sys.argv[1], float(sys.argv[2]), float(sys.argv[3])
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.connect(path)

def send(kind, body):
    s.sendall(struct.pack("<II", 8 + len(body), kind) + body)

def sync():
    send(1, b"")
    while True:
        n, kind = struct.unpack("<II", s.recv(8, socket.MSG_WAITALL))
        if n > 8:
            s.recv(n - 8, socket.MSG_WAITALL)
        if kind == 1:
            return

send(0, struct.pack("<HH", 1, 1))
KINDS = {"down": 18, "move": 19, "up": 20}
for step in sys.argv[4:]:
    p = step.split(":")
    if p[0] == "wait":
        time.sleep(float(p[1]))
        continue
    x, y = (float(p[2]) + 0.5) / w * 65535, (float(p[3]) + 0.5) / h * 65535
    values = [x, y] + [0.0] * 62
    # touchid, touch_type, then has_unaccelerated, a mask of 64 bits, a pad to
    # 8 bytes, the values, and the values with no acceleration.
    body = struct.pack("<II", int(p[1]), KINDS[p[0]])
    body += struct.pack("<I8s4x", 0, bytes([3, 0, 0, 0, 0, 0, 0, 0]))
    body += struct.pack("<64d", *values) + struct.pack("<64d", *([0.0] * 64))
    send(6, body)
    sync()
    time.sleep(0.02)
