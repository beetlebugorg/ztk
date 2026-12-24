# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
"""A small Wayland server for tests/wayland-icon.sh.

No compositor on the test machines has the protocol xdg-toplevel-icon-v1,
so this server has it. It offers wl_compositor, wl_shm, xdg_wm_base, and
xdg_toplevel_icon_manager_v1, sends the configure events of one toplevel,
and records each icon that the client sets: the size, the format, and the
pixels of each buffer. At the end of the connection it writes the icons as
JSON to the file of its second argument.

With DMABUF_NODE set to a DRM node (such as /dev/dri/renderD128), the
server also has zwp_linux_dmabuf_v1 version 4. Its default feedback has
that node as the main device and one tranche with XBGR8888 and the
modifiers of DMABUF_MODS (hex, separated by commas). The JSON then has
the key "dmabufs": the format, the modifier, and the size of each
buffer of create_immed, and the key "probes": the modifier and the result
of each import of the request create. With DMABUF_REJECT (hex modifiers,
separated by commas) the import of those modifiers fails: create gets
the event failed, and create_immed gets a protocol error that ends the
connection, as mutter does.

With TOUCH=1, the server also has wl_seat version 5 with a touch screen
and no pointer or keyboard. When the client sets the title "touch", it
sends two fingers to the toplevel surface, below the title bar that
the client draws: finger 0 goes down at (50, 80), moves to (90, 110),
and goes up; finger 1 goes down at (120, 100) and the compositor
cancels it. Then the seat loses the touch
screen. The JSON is then an object with the key "touch": the count of
each request of the client on its wl_touch ("get" and "release").
A title "finger ACTION WHERE X Y" sends one finger too: ACTION is down,
up, or tap, WHERE is top for the toplevel or popup for the last
xdg_popup, and the point is in the window geometry of that surface. The
server configures each popup at the place and the size of its
positioner, answers its frame callbacks, and gives its buffers back.

With RESIZE set to sizes such as "400x300,420x310", the server acts as
a compositor during a drag of the window edge: after each commit of the
toplevel that has a buffer, it sends the next size in a configure with the state resizing,
and it answers each frame callback. For each configure the JSON then has
the key "resize": the size of the configure, and for the first commit
after its ack, the window geometry and the size of the buffer.

With SCROLL=1, the server has wl_seat version 5 with only a pointer.
When the client sets the title "scroll", the pointer enters the
toplevel surface at (50, 80) and scrolls down 30 pixels with the source
finger, as a touchpad does, then moves to (150, 80) and scrolls down 30
pixels again. The JSON is then an object with the key "scroll": the
count of each pointer that the client got.

With XDG set, such as 6, the server has xdg_wm_base of that version, and it handles
each toplevel on its own: it configures it at its first commit, with the
state suspended when START=suspended, and answers its frame callbacks at
each commit. The title "suspend" of a toplevel gives it a configure with
the state suspended, and the title "resume" one with only the state
activated. The JSON is then an object with the key "xdg": for each
toplevel, in the order of their creation, the count of the buffers and of
the frame callbacks in the phases "before", "suspended", and "after".

The source of the wire format is the Wayland protocol document and the
protocol XML files (stable/xdg-shell, staging/xdg-toplevel-icon).

Use: python3 -I icon-server.py SOCKET OUT.json
"""

import array
import json
import mmap
import os
import socket
import struct
import sys

GLOBALS = [
    ("wl_compositor", 4),
    ("wl_shm", 1),
    ("xdg_wm_base", int(os.environ.get("XDG", "2"))),
    ("xdg_toplevel_icon_manager_v1", 1),
]
DMABUF_NODE = os.environ.get("DMABUF_NODE")
if DMABUF_NODE:
    GLOBALS.append(("zwp_linux_dmabuf_v1", 4))
# The modifiers (hex, separated by commas) that the import fails for.
DMABUF_REJECT = {int(m, 16) for m in os.environ.get("DMABUF_REJECT", "").split(",") if m}
TOUCH = os.environ.get("TOUCH") == "1"
RESIZE = [tuple(int(v) for v in s.split("x")) for s in os.environ.get("RESIZE", "").split(",") if s]
SCROLL = os.environ.get("SCROLL") == "1"
XDG = "XDG" in os.environ
if TOUCH or SCROLL:
    GLOBALS.append(("wl_seat", 5))
XBGR8888 = 0x34324258


class Server:
    def __init__(self, conn):
        self.conn = conn
        self.buf = b""
        self.fds = []
        # The interface of each object of the client.
        self.objects = {1: "wl_display"}
        self.pools = {}
        self.buffers = {}
        self.icons = {}
        self.set_icons = []
        self.toplevel_surface = None
        self.xdg_surface_of = {}
        self.configured = False
        self.serial = 1
        self.dmabufs = []
        self.probes = []
        self.next_server_id = 0xFF000000 - 1
        self.params = {}
        self.seat = None
        self.scroll = {"get": 0}
        self.touch = {"get": 0, "release": 0}
        # TOUCH: the size and the place of each xdg_positioner, and the
        # last xdg_popup with a role, by its surfaces.
        self.positioners = {}
        self.popup = None
        self.touch_ms = 5000
        # RESIZE: the configures sent, the serial of the last ack, the
        # window geometry, and the buffer attached to the toplevel.
        self.resize = []
        self.acked = None
        self.geometry = None
        self.attached = None
        self.next_size = 0
        self.callbacks = []
        self.shown = None
        # XDG: the record of each toplevel, by its wl_surface.
        self.tops = {}

    def send(self, obj, op, payload=b"", fd=None):
        msg = struct.pack("<II", obj, ((8 + len(payload)) << 16) | op) + payload
        if fd is None:
            self.conn.sendall(msg)
        else:
            self.conn.sendmsg([msg], [(socket.SOL_SOCKET, socket.SCM_RIGHTS, array.array("i", [fd]))])

    def feedback(self, fb):
        """Sends the default feedback: a table, the main device, and one tranche."""
        mods = [int(m, 16) for m in os.environ.get("DMABUF_MODS", "0").split(",")]
        table = b"".join(struct.pack("<IIQ", XBGR8888, 0, m) for m in mods)
        fd = os.memfd_create("table")
        os.write(fd, table)
        dev = struct.pack("<I", 8) + struct.pack("<Q", os.stat(DMABUF_NODE).st_rdev)
        self.send(fb, 1, struct.pack("<I", len(table)), fd)
        os.close(fd)
        self.send(fb, 2, dev)
        self.send(fb, 4, dev)
        idx = b"".join(struct.pack("<H", i) for i in range(len(mods)))
        idx += b"\0" * (-len(idx) % 4)
        self.send(fb, 5, struct.pack("<I", 2 * len(mods)) + idx)
        self.send(fb, 6, struct.pack("<I", 0))
        self.send(fb, 3)
        self.send(fb, 0)

    def scrolls(self):
        """Scrolls down 30 pixels with a finger at (50, 80), and again at (150, 80)."""
        p = next(o for o, i in self.objects.items() if i == "wl_pointer")
        fx = lambda v: struct.pack("<i", int(v * 256))
        frame = lambda: self.send(p, 5)
        self.send(p, 0, struct.pack("<II", 20, self.toplevel_surface) + fx(50) + fx(80))
        frame()
        for t, x in ((2000, None), (2010, 150)):
            if x is not None:
                self.send(p, 2, struct.pack("<I", t) + fx(x) + fx(80))
                frame()
            # axis_source finger (1), then axis vertical (0) of 30 pixels.
            self.send(p, 6, struct.pack("<I", 1))
            self.send(p, 4, struct.pack("<II", t + 1, 0) + fx(30))
            frame()

    def touches(self):
        """Sends two fingers to the toplevel surface, then removes the touch screen from the seat."""
        t = next(o for o, i in self.objects.items() if i == "wl_touch")
        fx = lambda v: struct.pack("<i", int(v * 256))
        frame = lambda: self.send(t, 3)
        self.send(t, 0, struct.pack("<III", 10, 1000, self.toplevel_surface) + struct.pack("<i", 0) + fx(50) + fx(80))
        frame()
        self.send(t, 2, struct.pack("<I", 1010) + struct.pack("<i", 0) + fx(90) + fx(110))
        frame()
        self.send(t, 1, struct.pack("<II", 11, 1020) + struct.pack("<i", 0))
        frame()
        self.send(t, 0, struct.pack("<III", 12, 1030, self.toplevel_surface) + struct.pack("<i", 1) + fx(120) + fx(100))
        frame()
        self.send(t, 4)
        self.send(self.seat, 0, struct.pack("<I", 0))

    def finger(self, action, where, x, y):
        """Sends one finger to the toplevel or to the last popup."""
        t = next(o for o, i in self.objects.items() if i == "wl_touch")
        surface, geo = (self.toplevel_surface, (0, 0)) if where == "top" else (self.popup["surface"], self.popup["geometry"])
        self.serial += 1
        self.touch_ms += 100
        if action != "up":
            at = struct.pack("<ii", int((float(x) + geo[0]) * 256), int((float(y) + geo[1]) * 256))
            self.send(t, 0, struct.pack("<IIIi", self.serial, self.touch_ms, surface, 0) + at)
            self.send(t, 3)
        if action != "down":
            self.send(t, 1, struct.pack("<IIi", self.serial, self.touch_ms + 50, 0))
            self.send(t, 3)

    def popup_request(self, obj, iface, op, body):
        """The requests of an xdg_popup. True when it answered."""
        u = lambda i: struct.unpack_from("<I", body, 4 * i)[0]
        if iface == "xdg_wm_base" and op == 1:
            self.objects[u(0)] = "xdg_positioner"
            self.positioners[u(0)] = {"size": (1, 1), "rect": (0, 0, 0, 0)}
            return True
        if iface == "xdg_positioner":
            if op == 1:
                self.positioners[obj]["size"] = struct.unpack_from("<2i", body)
            elif op == 2:
                self.positioners[obj]["rect"] = struct.unpack_from("<4i", body)
            return True
        if iface == "xdg_surface" and op == 2:
            self.objects[u(0)] = "xdg_popup"
            self.popup = {"id": u(0), "xdg": obj, "surface": self.xdg_surface_of[obj], "at": self.positioners[u(2)], "geometry": (0, 0), "fresh": 0, "shown": 0, "cbs": [], "configured": False}
            return True
        p = self.popup
        if p is None or obj not in (p["xdg"], p["surface"]):
            return False
        if iface == "xdg_surface" and op == 3:
            p["geometry"] = struct.unpack_from("<2i", body)
        elif iface == "wl_surface" and op == 1:
            p["fresh"] = u(0)
        elif iface == "wl_surface" and op == 3:
            self.objects[u(0)] = "wl_callback"
            p["cbs"].append(u(0))
        elif iface == "wl_surface" and op == 6 and not p["configured"]:
            p["configured"] = True
            self.serial += 1
            self.send(p["id"], 0, struct.pack("<4i", *p["at"]["rect"][:2], *p["at"]["size"]))
            self.send(p["xdg"], 0, struct.pack("<I", self.serial))
        elif iface == "wl_surface" and op == 6:
            if p["fresh"]:
                if p["shown"] and p["shown"] != p["fresh"]:
                    self.send(p["shown"], 0)
                p["shown"], p["fresh"] = p["fresh"], 0
            for cb in p["cbs"]:
                self.send(cb, 0, struct.pack("<I", 0))
                self.send(1, 1, struct.pack("<I", cb))
            p["cbs"] = []
        else:
            return False
        return True

    def resized(self):
        """Records a commit after the ack of a resize, answers the frame callbacks, and sends the next size."""
        # The buffer of the commit before is free again.
        if self.shown is not None and self.shown != self.attached:
            self.send(self.shown, 0)
        self.shown = self.attached
        last = self.resize[-1] if self.resize else None
        if last is not None and "geometry" not in last and self.acked == last["serial"]:
            buf = self.buffers.get(self.attached)
            last["geometry"] = self.geometry
            last["buffer"] = [buf[2], buf[3]] if buf else None
        for cb in self.callbacks:
            self.send(cb, 0, struct.pack("<I", 0))
            self.send(1, 1, struct.pack("<I", cb))
        self.callbacks = []
        if last is not None and "geometry" not in last:
            return
        # The drag starts after the first frame of the window.
        if self.attached is None or self.next_size >= len(RESIZE):
            return
        w, h = RESIZE[self.next_size]
        self.next_size += 1
        self.serial += 1
        top, xdg = self.xdg_surface_of[self.toplevel_surface]
        # The states: 3 is resizing, 4 is activated.
        self.send(top, 0, struct.pack("<iiI", w, h, 8) + struct.pack("<II", 3, 4))
        self.send(xdg, 0, struct.pack("<I", self.serial))
        self.resize.append({"serial": self.serial, "size": [w, h]})

    def xdg_configure(self, surface, states):
        """Sends a configure of a toplevel with the states and no size."""
        top, xdg = self.xdg_surface_of[surface]
        self.serial += 1
        self.send(top, 0, struct.pack("<iiI", 0, 0, 4 * len(states)) + struct.pack("<%dI" % len(states), *states))
        self.send(xdg, 0, struct.pack("<I", self.serial))

    def xdg_request(self, obj, iface, op, body):
        """The requests of XDG for one toplevel. True when it answered."""
        if iface == "wl_surface" and obj in self.tops:
            t = self.tops[obj]
            if op == 1:
                t["fresh"] = struct.unpack_from("<I", body)[0]
            elif op == 3:
                cb = struct.unpack_from("<I", body)[0]
                self.objects[cb] = "wl_callback"
                t["cbs"].append(cb)
            elif op == 6 and not t["configured"]:
                t["configured"] = True
                self.xdg_configure(obj, [9] if os.environ.get("START") == "suspended" else [4])
            elif op == 6:
                if t["fresh"]:
                    t["count"][t["phase"]]["buffers"] += 1
                    if t["shown"] and t["shown"] != t["fresh"]:
                        self.send(t["shown"], 0)
                    t["shown"], t["fresh"] = t["fresh"], 0
                for cb in t["cbs"]:
                    t["count"][t["phase"]]["callbacks"] += 1
                    self.send(cb, 0, struct.pack("<I", 0))
                    self.send(1, 1, struct.pack("<I", cb))
                t["cbs"] = []
            else:
                return False
            return True
        if iface == "xdg_toplevel" and op == 2:
            title = body[4 : 4 + struct.unpack_from("<I", body)[0] - 1]
            phase = {b"suspend": ("suspended", 9), b"resume": ("after", 4)}.get(title)
            for surface, t in self.tops.items():
                if phase and t["configured"] and self.xdg_surface_of[surface][0] == obj:
                    t["phase"] = phase[0]
                    self.xdg_configure(surface, [phase[1]])
        return False

    @staticmethod
    def string(s):
        b = s.encode() + b"\0"
        return struct.pack("<I", len(b)) + b + b"\0" * (-len(b) % 4)

    def read(self):
        data, anc, _, _ = self.conn.recvmsg(65536, socket.CMSG_SPACE(28 * 4))
        for level, kind, d in anc:
            if level == socket.SOL_SOCKET and kind == socket.SCM_RIGHTS:
                a = array.array("i")
                a.frombytes(d[: len(d) - (len(d) % 4)])
                self.fds.extend(a)
        if not data:
            return False
        self.buf += data
        while len(self.buf) >= 8:
            obj, word = struct.unpack_from("<II", self.buf)
            size, op = word >> 16, word & 0xFFFF
            if len(self.buf) < size:
                break
            body = self.buf[8:size]
            self.buf = self.buf[size:]
            if self.request(obj, op, body) is False:
                return False
        return True

    def request(self, obj, op, body):
        iface = self.objects.get(obj, "")
        if os.environ.get("SRV_DEBUG"):
            print("REQ", obj, iface, op, file=sys.stderr)
        u = lambda i: struct.unpack_from("<I", body, 4 * i)[0]
        i32 = lambda i: struct.unpack_from("<i", body, 4 * i)[0]
        if XDG and self.xdg_request(obj, iface, op, body):
            return None
        if TOUCH and self.popup_request(obj, iface, op, body):
            return None
        if iface == "wl_display" and op == 0:
            cb = u(0)
            self.send(cb, 0, struct.pack("<I", 0))
            self.send(1, 1, struct.pack("<I", cb))
        elif iface == "wl_display" and op == 1:
            reg = u(0)
            self.objects[reg] = "wl_registry"
            for n, (name, version) in enumerate(GLOBALS, 1):
                self.send(reg, 0, struct.pack("<I", n) + self.string(name) + struct.pack("<I", version))
        elif iface == "wl_registry" and op == 0:
            n = u(0)
            length = u(1)
            at = 8 + length + (-length % 4)
            _, new_id = struct.unpack_from("<II", body, at)
            name = GLOBALS[n - 1][0]
            self.objects[new_id] = name
            if name == "wl_shm":
                self.send(new_id, 0, struct.pack("<I", 0))
                self.send(new_id, 0, struct.pack("<I", 1))
            elif name == "wl_seat":
                self.seat = new_id
                self.send(new_id, 0, struct.pack("<I", 1 if SCROLL else 4))
            elif name == "xdg_toplevel_icon_manager_v1":
                self.send(new_id, 0, struct.pack("<i", 64))
                self.send(new_id, 1)
        elif iface == "wl_seat" and op == 0:
            self.objects[u(0)] = "wl_pointer"
            self.scroll["get"] += 1
        elif iface == "wl_seat" and op == 2:
            self.objects[u(0)] = "wl_touch"
            self.touch["get"] += 1
        elif iface == "wl_touch" and op == 0:
            self.touch["release"] += 1
        elif iface == "xdg_toplevel" and op == 2:
            length = u(0)
            if body[4 : 4 + length - 1] == b"touch" and self.toplevel_surface is not None:
                self.touches()
            if TOUCH and body[4:11] == b"finger ":
                self.finger(*body[11 : 4 + length - 1].decode().split())
            if body[4 : 4 + length - 1] == b"scroll" and self.toplevel_surface is not None:
                self.scrolls()
        elif iface == "wl_compositor" and op == 0:
            self.objects[u(0)] = "wl_surface"
        elif iface == "wl_surface" and op == 3:
            self.objects[u(0)] = "wl_callback"
            if obj == self.toplevel_surface:
                self.callbacks.append(u(0))
        elif iface == "wl_surface" and op == 1 and obj == self.toplevel_surface:
            self.attached = u(0)
        elif iface == "xdg_surface" and op == 3:
            self.geometry = [i32(2), i32(3)]
        elif iface == "xdg_surface" and op == 4:
            self.acked = u(0)
        elif iface == "wl_surface" and op == 6:
            if obj == self.toplevel_surface and not self.configured:
                self.configured = True
                top, xdg = self.xdg_surface_of[obj]
                self.send(top, 0, struct.pack("<iiI", 0, 0, 0))
                self.send(xdg, 0, struct.pack("<I", self.serial))
            elif obj == self.toplevel_surface and RESIZE:
                self.resized()
        elif iface == "xdg_wm_base" and op == 2:
            self.objects[u(0)] = "xdg_surface"
            self.xdg_surface_of[u(0)] = u(1)
        elif iface == "xdg_surface" and op == 1:
            self.objects[u(0)] = "xdg_toplevel"
            surface = self.xdg_surface_of[obj]
            self.toplevel_surface = surface
            count = {k: {"buffers": 0, "callbacks": 0} for k in ("before", "suspended", "after")}
            self.tops[surface] = {"configured": False, "phase": "before", "fresh": 0, "shown": 0, "cbs": [], "count": count}
            self.xdg_surface_of[surface] = (u(0), obj)
        elif iface == "wl_shm" and op == 0:
            self.objects[u(0)] = "wl_shm_pool"
            self.pools[u(0)] = (self.fds.pop(0), i32(1))
        elif iface == "wl_shm_pool" and op == 0:
            self.objects[u(0)] = "wl_buffer"
            self.buffers[u(0)] = (obj, i32(1), i32(2), i32(3), i32(4), u(5))
        elif iface == "zwp_linux_dmabuf_v1" and op == 2:
            self.objects[u(0)] = "zwp_linux_dmabuf_feedback_v1"
            self.feedback(u(0))
        elif iface == "zwp_linux_dmabuf_v1" and op == 1:
            self.objects[u(0)] = "zwp_linux_buffer_params_v1"
            self.params[u(0)] = []
        elif iface == "zwp_linux_buffer_params_v1" and op == 1:
            os.close(self.fds.pop(0))
            self.params[obj].append((u(3) << 32) | u(4))
        elif iface == "zwp_linux_buffer_params_v1" and op == 2:
            # create: the event created with a new wl_buffer, or failed.
            mod = self.params[obj][0]
            ok = mod not in DMABUF_REJECT
            self.probes.append({"modifier": mod, "ok": ok})
            if ok:
                self.next_server_id += 1
                self.objects[self.next_server_id] = "wl_buffer"
                self.send(obj, 0, struct.pack("<I", self.next_server_id))
            else:
                self.send(obj, 1)
        elif iface == "zwp_linux_buffer_params_v1" and op == 3:
            self.objects[u(0)] = "wl_buffer"
            self.dmabufs.append({"width": i32(1), "height": i32(2), "format": u(3), "modifiers": self.params[obj]})
            if self.params[obj][0] in DMABUF_REJECT:
                # As mutter does: a failed import of create_immed is a protocol error.
                msg = b"failed to import supplied dmabufs\0"
                msg += b"\0" * (-len(msg) % 4)
                self.send(1, 0, struct.pack("<III", obj, 7, len(b"failed to import supplied dmabufs") + 1) + msg)
                self.dmabufs[-1]["error"] = True
                return False
        elif iface == "xdg_toplevel_icon_manager_v1" and op == 1:
            self.objects[u(0)] = "xdg_toplevel_icon_v1"
            self.icons[u(0)] = []
        elif iface == "xdg_toplevel_icon_manager_v1" and op == 2:
            icon = u(1)
            top_ok = self.objects.get(u(0)) == "xdg_toplevel"
            self.set_icons.append({"toplevel": top_ok, "buffers": self.icons.get(icon, [])})
        elif iface == "xdg_toplevel_icon_v1" and op == 2:
            pool, offset, w, h, stride, fmt = self.buffers[u(0)]
            fd, size = self.pools[pool]
            with mmap.mmap(fd, size, prot=mmap.PROT_READ) as m:
                px = m[offset : offset + stride * h]
            self.icons[obj].append({"width": w, "height": h, "stride": stride, "format": fmt, "scale": i32(1), "pixels": px.hex()})


def main():
    path, out = sys.argv[1], sys.argv[2]
    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    srv.bind(path)
    srv.listen(1)
    srv.settimeout(30)
    conn, _ = srv.accept()
    s = Server(conn)
    try:
        while s.read():
            pass
    except (ConnectionResetError, BrokenPipeError):
        pass
    with open(out, "w") as f:
        if XDG:
            json.dump({"xdg": [t["count"] for t in s.tops.values()]}, f)
        elif RESIZE:
            json.dump({"resize": s.resize}, f)
        elif TOUCH:
            json.dump({"touch": s.touch}, f)
        elif SCROLL:
            json.dump({"scroll": s.scroll}, f)
        else:
            json.dump({"icons": s.set_icons, "dmabufs": s.dmabufs, "probes": s.probes} if DMABUF_NODE else s.set_icons, f)
    for fd, _ in s.pools.values():
        os.close(fd)


main()
