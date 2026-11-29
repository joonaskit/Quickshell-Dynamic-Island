"""Pure parts of bluetooth_agent.py: the pairing requests BlueZ sends its agent, the
island activity and the shell event each one shows as, and checking the answers.
No D-Bus, so it is tested by tests/test_bluetooth_agent_core.py (see docs/HELPERS.md).

BlueZ asks the agent (org.bluez.Agent1) for one of these:
  confirm          RequestConfirmation: does the device show this 6-digit code?
  authorize        RequestAuthorization: a device asks to pair, with nothing to compare
  service          AuthorizeService: a device asks to use a service (audio, files, ...)
  pin              RequestPinCode: type the device's PIN, such as 0000
  passkey          RequestPasskey: type the 6-digit code the device shows
  display-pin      DisplayPinCode: type this PIN on the device
  display-passkey  DisplayPasskey: type this code on the device (a keyboard)
The first five wait for an answer; the display ones only show a code until the device
is paired or BlueZ cancels.
"""
import json

ANSWERED = ("confirm", "authorize", "service", "pin", "passkey")
TYPED = ("pin", "passkey")
DISPLAYED = ("display-pin", "display-passkey")
KINDS = ANSWERED + DISPLAYED

# BlueZ gives up on an agent request after 60 seconds; answer before it does
TIMEOUT_MS = 55000

PAIR_ACTION = ("pair", "Pair")
ALLOW_ACTION = ("allow", "Allow")
CANCEL_ACTION = ("cancel", "Cancel")
ENTER_ACTION = ("enter", "Enter PIN")

ICON = "bluetooth"


def format_passkey(passkey):
    """A passkey as BlueZ's tools show it: six digits, with leading zeros"""
    return "%06d" % int(passkey)


def check_pin(value):
    """A typed PIN as BlueZ takes it (1 to 16 printable characters), or None"""
    text = str(value or "").strip()
    if 1 <= len(text) <= 16 and all(32 < ord(c) < 127 for c in text):
        return text
    return None


def check_passkey(value):
    """A typed passkey as a number from 0 to 999999, or None"""
    text = str(value or "").strip()
    if text.isdigit() and len(text) <= 6:
        return int(text)
    return None


def service_needs_asking(paired):
    """AuthorizeService from a paired device is allowed, as KDE's agent does; others are asked"""
    return not paired


class Request:
    def __init__(self, request_id, kind, mac, name, code=None):
        self.id = request_id
        self.kind = kind
        self.mac = mac
        self.name = name or mac
        self.code = code

    def code_text(self):
        if self.kind in ("confirm", "passkey", "display-passkey") and self.code is not None:
            return format_passkey(self.code)
        return str(self.code or "")

    def activity(self):
        """The fields of the island activity that shows this request"""
        name = self.name
        if self.kind == "confirm":
            title, text, actions = "Pair with %s?" % name, "Check that it shows %s" % self.code_text(), [PAIR_ACTION, CANCEL_ACTION]
        elif self.kind == "authorize":
            title, text, actions = "Pair with %s?" % name, "It asks to pair with this computer", [PAIR_ACTION, CANCEL_ACTION]
        elif self.kind == "service":
            title, text, actions = "Allow %s to connect?" % name, "It is not paired with this computer", [ALLOW_ACTION, CANCEL_ACTION]
        elif self.kind in TYPED:
            title, text, actions = "Pair with %s" % name, "Type its PIN in Settings, Bluetooth", [ENTER_ACTION, CANCEL_ACTION]
        else:
            title, text, actions = "Pair with %s" % name, "Type %s on it, then press Enter" % self.code_text(), [CANCEL_ACTION]
        return {
            "title": title,
            "text": text,
            "icon": ICON,
            "priority": "high",
            "actions": [list(a) for a in actions],
        }

    def event(self):
        """The line that tells the shell about this request"""
        return {"type": "request", "id": self.id, "kind": self.kind, "mac": self.mac, "name": self.name, "code": self.code_text()}


class Requests:
    """The requests waiting for an answer or showing a code, by id"""

    def __init__(self):
        self.items = {}
        self.counter = 0

    def add(self, kind, mac, name, code=None):
        if kind not in KINDS:
            raise ValueError("unknown request kind: %s" % kind)
        self.counter += 1
        req = Request("pair-%d" % self.counter, kind, mac, name, code)
        self.items[req.id] = req
        return req

    def get(self, request_id):
        return self.items.get(request_id)

    def remove(self, request_id):
        return self.items.pop(request_id, None)

    def for_device(self, mac):
        return [r for r in self.items.values() if r.mac == mac]

    def all(self):
        return list(self.items.values())


def answer_value(req, value):
    """What to reply for an accepted request: None for a yes, the PIN or passkey for a typed
    one. Raises ValueError when a typed value is not valid."""
    if req.kind == "pin":
        pin = check_pin(value)
        if pin is None:
            raise ValueError("A PIN is 1 to 16 letters or digits")
        return pin
    if req.kind == "passkey":
        passkey = check_passkey(value)
        if passkey is None:
            raise ValueError("The code is up to 6 digits")
        return passkey
    return None


def parse_command(line):
    """A line from the shell: {"cmd": "accept", "id": ..., "value": ...} or
    {"cmd": "reject", "id": ...}. None for anything else."""
    try:
        data = json.loads(line)
    except ValueError:
        return None
    if not isinstance(data, dict) or data.get("cmd") not in ("accept", "reject") or not isinstance(data.get("id"), str):
        return None
    value = data.get("value")
    return {"cmd": data["cmd"], "id": data["id"], "value": value if isinstance(value, (str, int)) else None}
