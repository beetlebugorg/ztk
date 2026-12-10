# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Sends the WM_DELETE_WINDOW message of the ICCCM to an X window, as a
# window manager does for its close button. The display has no
# authority: the server of the test runs with no access control.
# Use: python3 -I tests/x11/delete-window.py DISPLAY WINDOW
import socket
import struct
import sys


def pad(n):
    return (n + 3) & ~3


def main():
    num = sys.argv[1].lstrip(":").split(".")[0]
    win = int(sys.argv[2], 0)
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.connect("/tmp/.X11-unix/X" + num)
    s.sendall(struct.pack("<BxHHHHxx", ord("l"), 11, 0, 0, 0))

    def read(n):
        b = b""
        while len(b) < n:
            c = s.recv(n - len(b))
            if not c:
                raise SystemExit("the server closed the connection")
            b += c
        return b

    head = read(8)
    if head[0] != 1:
        raise SystemExit("the server refused the connection")
    read(struct.unpack("<H", head[6:8])[0] * 4)

    def atom(name):
        data = name.encode()
        s.sendall(struct.pack("<BBHHxx", 16, 0, 2 + pad(len(data)) // 4, len(data)) + data + b"\0" * (pad(len(data)) - len(data)))
        while True:
            r = read(32)
            if r[0] == 1:
                read(struct.unpack("<I", r[4:8])[0] * 4)
                return struct.unpack("<I", r[8:12])[0]
            if r[0] == 0:
                raise SystemExit("InternAtom failed")

    protocols = atom("WM_PROTOCOLS")
    delete = atom("WM_DELETE_WINDOW")
    # ClientMessage (33), format 32, with the atom and the time 0.
    ev = struct.pack("<BBHII", 33, 32, 0, win, protocols) + struct.pack("<IIIII", delete, 0, 0, 0, 0)
    # SendEvent (25): propagate false, the window, an event mask of 0.
    s.sendall(struct.pack("<BBHII", 25, 0, 11, win, 0) + ev)
    # GetInputFocus (43) as a round trip, so the event goes out before the close.
    s.sendall(struct.pack("<BxH", 43, 1))
    while read(32)[0] != 1:
        pass
    s.close()


main()
