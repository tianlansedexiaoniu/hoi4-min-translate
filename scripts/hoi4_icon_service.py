#!/usr/bin/env python3
"""最小 FileManager1 D-Bus 服务：只满足 xfdesktop 启动桌面图标时的依赖，不依赖 thunar。"""
import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

DBusGMainLoop(set_as_default=True)

class FileManager1(dbus.service.Object):
    def __init__(self):
        bus = dbus.SessionBus()
        name = dbus.service.BusName('org.freedesktop.FileManager1', bus=bus)
        super().__init__(name, '/org/freedesktop/FileManager1')

    @dbus.service.method('org.freedesktop.FileManager1', in_signature='asas', out_signature='')
    def ShowFolders(self, uris, startup_id):
        pass

    @dbus.service.method('org.freedesktop.FileManager1', in_signature='asas', out_signature='')
    def ShowItems(self, uris, startup_id):
        pass

    @dbus.service.method('org.freedesktop.FileManager1', in_signature='sasas', out_signature='')
    def ShowItemProperties(self, item, uris, startup_id):
        pass

FileManager1()
GLib.MainLoop().run()
