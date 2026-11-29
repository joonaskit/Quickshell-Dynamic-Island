"""Tests for scripts/bluetooth_agent_core.py. Run with ./test.sh."""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "scripts"))

import bluetooth_agent_core as core  # noqa: E402

MAC = "AA:BB:CC:DD:EE:FF"


class CodesTest(unittest.TestCase):
    def test_passkey_has_six_digits(self):
        self.assertEqual(core.format_passkey(42), "000042")
        self.assertEqual(core.format_passkey(123456), "123456")

    def test_check_pin(self):
        self.assertEqual(core.check_pin(" 0000 "), "0000")
        self.assertEqual(core.check_pin("A1b2"), "A1b2")
        self.assertIsNone(core.check_pin(""))
        self.assertIsNone(core.check_pin("x" * 17))
        self.assertIsNone(core.check_pin("12 34"))
        self.assertIsNone(core.check_pin("é1"))
        self.assertIsNone(core.check_pin(None))

    def test_check_passkey(self):
        self.assertEqual(core.check_passkey("012345"), 12345)
        self.assertEqual(core.check_passkey("7"), 7)
        self.assertIsNone(core.check_passkey("1234567"))
        self.assertIsNone(core.check_passkey("12a"))
        self.assertIsNone(core.check_passkey("-1"))
        self.assertIsNone(core.check_passkey(""))

    def test_service_from_paired_device_is_allowed(self):
        self.assertFalse(core.service_needs_asking(True))
        self.assertTrue(core.service_needs_asking(False))


class RequestsTest(unittest.TestCase):
    def test_ids_are_unique_and_removable(self):
        reqs = core.Requests()
        a = reqs.add("confirm", MAC, "Phone", 1)
        b = reqs.add("pin", MAC, "Car")
        self.assertNotEqual(a.id, b.id)
        self.assertIs(reqs.get(a.id), a)
        self.assertEqual(len(reqs.for_device(MAC)), 2)
        self.assertIs(reqs.remove(a.id), a)
        self.assertIsNone(reqs.get(a.id))
        self.assertIsNone(reqs.remove("pair-99"))
        self.assertEqual(reqs.all(), [b])

    def test_unknown_kind(self):
        with self.assertRaises(ValueError):
            core.Requests().add("nope", MAC, "x")

    def test_name_falls_back_to_address(self):
        self.assertEqual(core.Requests().add("authorize", MAC, "").name, MAC)


class ActivityTest(unittest.TestCase):
    def activity(self, kind, code=None):
        return core.Requests().add(kind, MAC, "Pixel 8", code).activity()

    def test_confirm(self):
        a = self.activity("confirm", 4821)
        self.assertEqual(a["title"], "Pair with Pixel 8?")
        self.assertEqual(a["text"], "Check that it shows 004821")
        self.assertEqual(a["actions"], [["pair", "Pair"], ["cancel", "Cancel"]])
        self.assertEqual(a["priority"], "high")
        self.assertEqual(a["icon"], "bluetooth")

    def test_authorize_and_service(self):
        self.assertEqual(self.activity("authorize")["actions"][0], ["pair", "Pair"])
        service = self.activity("service")
        self.assertEqual(service["title"], "Allow Pixel 8 to connect?")
        self.assertEqual(service["actions"][0], ["allow", "Allow"])

    def test_typed_points_to_settings(self):
        for kind in ("pin", "passkey"):
            a = self.activity(kind)
            self.assertEqual(a["actions"], [["enter", "Enter PIN"], ["cancel", "Cancel"]])
            self.assertIn("Settings", a["text"])

    def test_display(self):
        self.assertEqual(self.activity("display-passkey", 99)["text"], "Type 000099 on it, then press Enter")
        self.assertEqual(self.activity("display-pin", "1234")["text"], "Type 1234 on it, then press Enter")
        self.assertEqual(self.activity("display-pin", "1234")["actions"], [["cancel", "Cancel"]])

    def test_event(self):
        req = core.Requests().add("confirm", MAC, "Pixel 8", 5)
        self.assertEqual(req.event(), {"type": "request", "id": req.id, "kind": "confirm", "mac": MAC, "name": "Pixel 8", "code": "000005"})
        self.assertEqual(core.Requests().add("pin", MAC, "Car").event()["code"], "")


class AnswerTest(unittest.TestCase):
    def test_yes_no_requests_take_no_value(self):
        req = core.Requests().add("confirm", MAC, "x", 1)
        self.assertIsNone(core.answer_value(req, "anything"))

    def test_typed_values(self):
        reqs = core.Requests()
        self.assertEqual(core.answer_value(reqs.add("pin", MAC, "x"), "0000"), "0000")
        self.assertEqual(core.answer_value(reqs.add("passkey", MAC, "x"), "000123"), 123)
        with self.assertRaises(ValueError):
            core.answer_value(reqs.add("pin", MAC, "x"), "")
        with self.assertRaises(ValueError):
            core.answer_value(reqs.add("passkey", MAC, "x"), "abc")


class CommandTest(unittest.TestCase):
    def test_parse(self):
        self.assertEqual(core.parse_command('{"cmd": "accept", "id": "pair-1", "value": "0000"}'),
                         {"cmd": "accept", "id": "pair-1", "value": "0000"})
        self.assertEqual(core.parse_command('{"cmd": "reject", "id": "pair-2"}'), {"cmd": "reject", "id": "pair-2", "value": None})

    def test_bad_lines(self):
        for line in ("", "not json", "[]", '{"cmd": "accept"}', '{"cmd": "delete", "id": "pair-1"}', '{"cmd": "accept", "id": 3}'):
            self.assertIsNone(core.parse_command(line), line)
        self.assertIsNone(core.parse_command('{"cmd": "accept", "id": "p", "value": [1]}')["value"])


if __name__ == "__main__":
    unittest.main()
