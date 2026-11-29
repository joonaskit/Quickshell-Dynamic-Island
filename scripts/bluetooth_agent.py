#!/usr/bin/env python3
"""The shell's Bluetooth pairing agent (docs/HELPERS.md), run outside KDE, where
KDE's own agent answers BlueZ instead.

Registers an org.bluez.Agent1 on the system bus and asks to be BlueZ's default
agent, so devices that want a code confirmed or typed (phones, keyboards, old car
kits) can pair. Each request shows as an island activity through the Activities API
(docs/ACTIVITIES_API.md), as any other app's would, and is also sent to the shell,
whose Bluetooth settings tab can answer it too and is the only place to type a PIN.
The logic is in bluetooth_agent_core.py.

Prints one JSON object per line for BluetoothService:
  {"type": "status", "state": "active"}       registered as BlueZ's agent
  {"type": "status", "state": "waiting"}      BlueZ is not running
  {"type": "request", "id", "kind", "mac", "name", "code"}
  {"type": "done", "id"}                      answered, cancelled or timed out
  {"type": "error", "id", "message"}          a typed answer was not valid
  {"type": "open", "id"}                      "Enter PIN" was pressed in the island
Reads one JSON object per line from the shell (stdin):
  {"cmd": "accept", "id", "value"}            value: the PIN or passkey for a typed request
  {"cmd": "reject", "id"}
"""
import json
import os
import signal
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import dbus  # noqa: E402
import dbus.mainloop.glib  # noqa: E402
import dbus.service  # noqa: E402
from gi.repository import GLib  # noqa: E402

import bluetooth_agent_core as core  # noqa: E402

BLUEZ = "org.bluez"
AGENT_PATH = "/org/quickshell/island/BluetoothAgent"
AGENT_IFACE = "org.bluez.Agent1"
MANAGER_IFACE = "org.bluez.AgentManager1"
DEVICE_IFACE = "org.bluez.Device1"
CAPABILITY = "KeyboardDisplay"

ISLAND_NAME = "org.quickshell.IslandActivities"
ISLAND_PATH = "/org/quickshell/IslandActivities"
ISLAND_IFACE = "org.quickshell.IslandActivities1"
SUPPORTED_VERSION = 1


def emit(obj):
    print(json.dumps(obj), flush=True)


def log(text):
    print("bluetooth_agent.py: %s" % text, file=sys.stderr, flush=True)


class Rejected(dbus.DBusException):
    _dbus_error_name = "org.bluez.Error.Rejected"


class Canceled(dbus.DBusException):
    _dbus_error_name = "org.bluez.Error.Canceled"


def to_dbus(fields):
    out = {}
    for key, value in fields.items():
        if key == "actions":
            out[key] = dbus.Array([dbus.Struct(a, signature="ss") for a in value], signature="(ss)")
        else:
            out[key] = dbus.String(value)
    return dbus.Dictionary(out, signature="sv")


class Agent(dbus.service.Object):
    """org.bluez.Agent1. Each method that needs an answer replies later, through the helper."""

    def __init__(self, helper, bus):
        self.helper = helper
        super().__init__(bus, AGENT_PATH)

    @dbus.service.method(AGENT_IFACE, in_signature="", out_signature="")
    def Release(self):
        self.helper.on_released()

    @dbus.service.method(AGENT_IFACE, in_signature="o", out_signature="s", async_callbacks=("reply", "error"))
    def RequestPinCode(self, device, reply, error):
        self.helper.ask("pin", device, None, reply, error)

    @dbus.service.method(AGENT_IFACE, in_signature="os", out_signature="")
    def DisplayPinCode(self, device, pincode):
        self.helper.show("display-pin", device, str(pincode))

    @dbus.service.method(AGENT_IFACE, in_signature="o", out_signature="u", async_callbacks=("reply", "error"))
    def RequestPasskey(self, device, reply, error):
        self.helper.ask("passkey", device, None, reply, error)

    @dbus.service.method(AGENT_IFACE, in_signature="ouq", out_signature="")
    def DisplayPasskey(self, device, passkey, entered):
        self.helper.show("display-passkey", device, int(passkey))

    @dbus.service.method(AGENT_IFACE, in_signature="ou", out_signature="", async_callbacks=("reply", "error"))
    def RequestConfirmation(self, device, passkey, reply, error):
        self.helper.ask("confirm", device, int(passkey), reply, error)

    @dbus.service.method(AGENT_IFACE, in_signature="o", out_signature="", async_callbacks=("reply", "error"))
    def RequestAuthorization(self, device, reply, error):
        self.helper.ask("authorize", device, None, reply, error)

    @dbus.service.method(AGENT_IFACE, in_signature="os", out_signature="", async_callbacks=("reply", "error"))
    def AuthorizeService(self, device, uuid, reply, error):
        if not core.service_needs_asking(self.helper.is_paired(device)):
            reply()
            return
        self.helper.ask("service", device, None, reply, error)

    @dbus.service.method(AGENT_IFACE, in_signature="", out_signature="")
    def Cancel(self):
        self.helper.cancel_all()


class Helper:
    def __init__(self, system_bus, session_bus):
        self.system = system_bus
        self.session = session_bus
        self.requests = core.Requests()
        # Per request id: (reply, error, timeout source) for one that waits for an answer
        self.pending = {}
        # Per request id: the device's object path, to end a shown code once it is paired
        self.paths = {}
        self.island = None
        self.agent = Agent(self, system_bus)
        self.loop = GLib.MainLoop()

    # -- BlueZ ------------------------------------------------------------

    def on_bluez_owner(self, owner):
        if not owner:
            self.cancel_all()
            emit({"type": "status", "state": "waiting"})
            return
        try:
            manager = dbus.Interface(self.system.get_object(BLUEZ, "/org/bluez", introspect=False), MANAGER_IFACE)
            manager.RegisterAgent(dbus.ObjectPath(AGENT_PATH), CAPABILITY, timeout=10)
            manager.RequestDefaultAgent(dbus.ObjectPath(AGENT_PATH), timeout=10)
            emit({"type": "status", "state": "active"})
        except dbus.exceptions.DBusException as err:
            log("cannot register with BlueZ: %s" % err)
            emit({"type": "status", "state": "waiting"})

    def on_released(self):
        self.cancel_all()
        emit({"type": "status", "state": "waiting"})

    def device_props(self, path):
        try:
            obj = self.system.get_object(BLUEZ, path, introspect=False)
            return dbus.Interface(obj, dbus.PROPERTIES_IFACE).GetAll(DEVICE_IFACE, timeout=5)
        except dbus.exceptions.DBusException:
            return {}

    def is_paired(self, path):
        return bool(self.device_props(path).get("Paired", False))

    def on_device_changed(self, iface, changed, invalidated, path=None):
        if iface != DEVICE_IFACE or not changed.get("Paired", False):
            return
        # A shown code is done once the device it was for is paired
        for request_id, device_path in list(self.paths.items()):
            req = self.requests.get(request_id)
            if device_path == path and req is not None and req.kind in core.DISPLAYED:
                self.finish(request_id)

    # -- requests ---------------------------------------------------------

    def add(self, kind, path, code):
        props = self.device_props(path)
        mac = str(props.get("Address", ""))
        name = str(props.get("Alias", "") or props.get("Name", ""))
        req = self.requests.add(kind, mac, name, code)
        self.paths[req.id] = str(path)
        emit(req.event())
        self.show_activity(req)
        return req

    def ask(self, kind, path, code, reply, error):
        req = self.add(kind, path, code)
        source = GLib.timeout_add(core.TIMEOUT_MS, self.on_timeout, req.id)
        self.pending[req.id] = (reply, error, source)

    def show(self, kind, path, code):
        # A new code for the same device replaces the one shown (a keyboard asks again)
        props = self.device_props(path)
        for old in self.requests.for_device(str(props.get("Address", ""))):
            if old.kind in core.DISPLAYED:
                self.finish(old.id)
        req = self.add(kind, path, code)
        GLib.timeout_add(core.TIMEOUT_MS, self.on_timeout, req.id)

    def accept(self, request_id, value=None):
        req = self.requests.get(request_id)
        if req is None or req.kind not in core.ANSWERED:
            return
        try:
            answer = core.answer_value(req, value)
        except ValueError as err:
            emit({"type": "error", "id": request_id, "message": str(err)})
            return
        reply = self.pending[request_id][0] if request_id in self.pending else None
        self.finish(request_id)
        if reply is None:
            return
        if req.kind == "pin":
            reply(dbus.String(answer))
        elif req.kind == "passkey":
            reply(dbus.UInt32(answer))
        else:
            reply()

    def reject(self, request_id):
        req = self.requests.get(request_id)
        if req is None:
            return
        error = self.pending[request_id][1] if request_id in self.pending else None
        self.finish(request_id)
        if error is not None:
            error(Rejected("Rejected by the user"))

    def on_timeout(self, request_id):
        error = self.pending[request_id][1] if request_id in self.pending else None
        if request_id in self.pending:
            # The source is ending now; finish must not remove it again
            self.pending[request_id] = (None, None, None)
        self.finish(request_id)
        if error is not None:
            error(Canceled("No answer"))
        return False

    def cancel_all(self):
        for req in self.requests.all():
            error = self.pending[req.id][1] if req.id in self.pending else None
            self.finish(req.id)
            if error is not None:
                error(Canceled("Cancelled"))

    def finish(self, request_id):
        """Forgets a request and takes it out of the island and the shell"""
        if self.requests.remove(request_id) is None:
            return
        self.paths.pop(request_id, None)
        waiting = self.pending.pop(request_id, None)
        if waiting is not None and waiting[2] is not None:
            GLib.source_remove(waiting[2])
        emit({"type": "done", "id": request_id})
        if self.island is not None:
            self.island.Dismiss(request_id, reply_handler=lambda: None, error_handler=lambda err: None)

    # -- the island -------------------------------------------------------

    def on_island_owner(self, owner):
        self.island = self.connect_island() if owner else None
        if self.island is not None:
            for req in self.requests.all():
                self.show_activity(req)

    def connect_island(self):
        try:
            obj = self.session.get_object(ISLAND_NAME, ISLAND_PATH, introspect=False)
            version = dbus.Interface(obj, dbus.PROPERTIES_IFACE).Get(ISLAND_IFACE, "Version", timeout=5)
            if int(version) != SUPPORTED_VERSION:
                log("unsupported Activities API version %s" % version)
                return None
            return dbus.Interface(obj, ISLAND_IFACE)
        except dbus.exceptions.DBusException as err:
            log("cannot reach the island: %s" % err)
            return None

    def show_activity(self, req):
        if self.island is None:
            return
        self.island.Show(req.id, to_dbus(req.activity()), reply_handler=lambda: None,
                         error_handler=lambda err: log("cannot show %s: %s" % (req.id, err)))

    def on_action(self, activity_id, action):
        request_id = str(activity_id)
        if self.requests.get(request_id) is None:
            return
        if action in ("pair", "allow"):
            self.accept(request_id)
        elif action == "cancel":
            self.reject(request_id)
        elif action == "enter":
            emit({"type": "open", "id": request_id})

    def on_dismissed(self, activity_id):
        # Closing the prompt in the island answers no
        if self.requests.get(str(activity_id)) is not None:
            self.reject(str(activity_id))

    # -- the shell --------------------------------------------------------

    def handle_command(self, line):
        cmd = core.parse_command(line)
        if cmd is None:
            return
        if cmd["cmd"] == "accept":
            self.accept(cmd["id"], cmd["value"])
        else:
            self.reject(cmd["id"])

    def run(self):
        self.system.watch_name_owner(BLUEZ, self.on_bluez_owner)
        self.system.add_signal_receiver(self.on_device_changed, "PropertiesChanged", dbus.PROPERTIES_IFACE, BLUEZ,
                                        path_keyword="path")
        self.session.watch_name_owner(ISLAND_NAME, self.on_island_owner)
        self.session.add_signal_receiver(self.on_action, "ActionInvoked", ISLAND_IFACE, ISLAND_NAME)
        self.session.add_signal_receiver(self.on_dismissed, "Dismissed", ISLAND_IFACE, ISLAND_NAME)

        pending = bytearray()

        def on_stdin(fd, condition):
            # Read the fd directly: a buffered readline() could hold complete lines
            # that the watch never reports again
            data = os.read(fd, 65536) if condition & GLib.IO_IN else b""
            if not data:
                # The shell closed our stdin: it is gone, so are we
                self.loop.quit()
                return False
            pending.extend(data)
            while b"\n" in pending:
                line, _, rest = bytes(pending).partition(b"\n")
                pending[:] = rest
                self.handle_command(line.decode("utf-8", errors="replace"))
            return True

        GLib.io_add_watch(sys.stdin.fileno(), GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR, on_stdin)
        signal.signal(signal.SIGINT, lambda *a: self.loop.quit())
        signal.signal(signal.SIGTERM, lambda *a: self.loop.quit())
        self.loop.run()
        self.cancel_all()
        try:
            manager = dbus.Interface(self.system.get_object(BLUEZ, "/org/bluez", introspect=False), MANAGER_IFACE)
            manager.UnregisterAgent(dbus.ObjectPath(AGENT_PATH), timeout=2)
        except dbus.exceptions.DBusException:
            pass


def main():
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    try:
        session_bus = dbus.SessionBus()
        # tests/test_bluetooth_agent_sandbox.py runs a fake BlueZ on the sandbox's session bus
        system_bus = session_bus if os.environ.get("ISLAND_AGENT_BLUEZ_BUS") == "session" else dbus.SystemBus()
    except dbus.exceptions.DBusException as err:
        log("cannot connect to D-Bus: %s" % err)
        sys.exit(1)
    Helper(system_bus, session_bus).run()


if __name__ == "__main__":
    main()
