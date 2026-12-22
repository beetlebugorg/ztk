# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
"""A small settings portal for tests/wayland-titlebar.sh.

It has the name org.freedesktop.portal.Desktop on the session bus of the
test, and answers ReadOne of org.freedesktop.portal.Settings with a light
color scheme and the button layout of its first argument. After SECONDS
it sends SettingChanged with the layout of its second argument.

Use: python3 -I settings-portal.py LAYOUT NEXT SECONDS
"""

import sys

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

WM = "org.gnome.desktop.wm.preferences"
IFACE = "org.freedesktop.portal.Settings"
VALUES = {
    ("org.freedesktop.appearance", "color-scheme"): dbus.UInt32(2, variant_level=1),
    (WM, "button-layout"): dbus.String(sys.argv[1], variant_level=1),
}


class Portal(dbus.service.Object):
    @dbus.service.method(IFACE, in_signature="ss", out_signature="v")
    def ReadOne(self, namespace, key):
        if (namespace, key) not in VALUES:
            raise dbus.exceptions.DBusException("no such key", name="org.freedesktop.portal.Error.NotFound")
        return VALUES[(namespace, key)]

    @dbus.service.signal(IFACE, signature="ssv")
    def SettingChanged(self, namespace, key, value):
        pass


DBusGMainLoop(set_as_default=True)
bus = dbus.SessionBus()
portal = Portal(bus, "/org/freedesktop/portal/desktop")
name = dbus.service.BusName("org.freedesktop.portal.Desktop", bus)


def change():
    VALUES[(WM, "button-layout")] = dbus.String(sys.argv[2], variant_level=1)
    portal.SettingChanged(WM, "button-layout", VALUES[(WM, "button-layout")])
    return False


GLib.timeout_add(int(float(sys.argv[3]) * 1000), change)
GLib.MainLoop().run()
