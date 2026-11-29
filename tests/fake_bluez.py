#!/usr/bin/env python3
"""A stand-in for BlueZ on the session bus, for tests/test_bluetooth_agent_sandbox.py.

    fake_bluez.py RESULT_LOG

Owns org.bluez with an AgentManager1 at /org/bluez and two devices: Phone (not
paired) and Headset (paired). Once an agent registers and asks to be the default,
it sends the agent four requests at once and writes each outcome to RESULT_LOG as a
JSON line {"call": ..., "ok": true, "value": ...} or {"call": ..., "ok": false,
"error": ...}, then exits.
"""
import json
import sys

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

PHONE = "/org/bluez/hci0/dev_AA_BB_CC_DD_EE_01"
HEADSET = "/org/bluez/hci0/dev_AA_BB_CC_DD_EE_02"
DEVICES = {
    PHONE: {"Address": "AA:BB:CC:DD:EE:01", "Alias": "Phone", "Paired": False},
    HEADSET: {"Address": "AA:BB:CC:DD:EE:02", "Alias": "Headset", "Paired": True},
}
AGENT_IFACE = "org.bluez.Agent1"
CALLS = 4


class UnknownMethod(dbus.DBusException):
    _dbus_error_name = "org.freedesktop.DBus.Error.UnknownMethod"


def check_path(path):
    """dbus-python does not check a method's signature; BlueZ does, so an agent path sent
    as a string ("s" in place of "o") is refused here as BlueZ refuses it"""
    if not isinstance(path, dbus.ObjectPath):
        raise UnknownMethod("the agent path must be an object path")


class Device(dbus.service.Object):
    def __init__(self, bus, path):
        self.props = DEVICES[path]
        super().__init__(bus, path)

    @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature="s", out_signature="a{sv}")
    def GetAll(self, iface):
        return {k: (dbus.Boolean(v) if isinstance(v, bool) else dbus.String(v)) for k, v in self.props.items()}


class Manager(dbus.service.Object):
    def __init__(self, bus, log, loop):
        self.bus = bus
        self.log = log
        self.loop = loop
        self.agent = None
        self.results = 0
        super().__init__(bus, "/org/bluez")

    @dbus.service.method("org.bluez.AgentManager1", in_signature="os", out_signature="", sender_keyword="sender")
    def RegisterAgent(self, path, capability, sender=None):
        check_path(path)
        self.agent = (sender, path)

    @dbus.service.method("org.bluez.AgentManager1", in_signature="o", out_signature="")
    def RequestDefaultAgent(self, path):
        check_path(path)
        GLib.idle_add(self.send_requests)

    @dbus.service.method("org.bluez.AgentManager1", in_signature="o", out_signature="")
    def UnregisterAgent(self, path):
        check_path(path)

    def record(self, call, entry):
        entry["call"] = call
        self.log.write(json.dumps(entry) + "\n")
        self.log.flush()
        self.results += 1
        if self.results == CALLS:
            self.loop.quit()

    def call(self, call, method, *args):
        sender, path = self.agent
        agent = dbus.Interface(self.bus.get_object(sender, path, introspect=False), AGENT_IFACE)
        getattr(agent, method)(
            *args, timeout=30,
            reply_handler=lambda *value: self.record(call, {"ok": True, "value": [str(v) for v in value]}),
            error_handler=lambda err: self.record(call, {"ok": False, "error": err.get_dbus_name()}))

    def send_requests(self):
        self.call("service-paired", "AuthorizeService", dbus.ObjectPath(HEADSET), "0000110b-0000-1000-8000-00805f9b34fb")
        self.call("confirm", "RequestConfirmation", dbus.ObjectPath(PHONE), dbus.UInt32(4821))
        self.call("pin", "RequestPinCode", dbus.ObjectPath(PHONE))
        self.call("authorize", "RequestAuthorization", dbus.ObjectPath(PHONE))
        return False


def main():
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    name = dbus.service.BusName("org.bluez", bus)  # noqa: F841
    loop = GLib.MainLoop()
    with open(sys.argv[1], "w") as log:
        devices = [Device(bus, path) for path in DEVICES]  # noqa: F841
        Manager(bus, log, loop)
        GLib.timeout_add_seconds(25, loop.quit)
        loop.run()


if __name__ == "__main__":
    main()
